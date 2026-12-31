// Implémentation gamescope de [CompositorPort], au-dessus d'un [X11Session].
//
// Gamescope n'a pas de commandes de fenêtrage : il affiche, en plein écran, la
// fenêtre dont la propriété `STEAM_GAME` correspond au premier appid de la
// propriété `GAMESCOPECTRL_BASELAYER_APPID` de la racine. On donne donc à
// chaque application et au launcher un appid propre, puis on bascule la liste.
// Seul endroit qui connaît ces atomes.
//
// Avec `STEAM_MULTIPLE_XWAYLANDS=1`, gamescope a plusieurs Xwayland et Steam
// ouvre les jeux sur le second : les fenêtres d'application sont cherchées sur
// toutes les sessions, la base layer reste écrite sur la racine de la
// principale (voir [X11SessionGroup] pour les identifiants de fenêtre).

import 'dart:async';

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/gamescope/gamescope_app_ids.dart';
import 'package:switch_launcher/src/gamescope/x11_session_group.dart';
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

const _baselineProperty = 'GAMESCOPECTRL_BASELAYER_APPID';
const _focusedWindowProperty = 'GAMESCOPE_FOCUSED_WINDOW';
const _appIdProperty = 'STEAM_GAME';
const _overlayProperty = 'STEAM_OVERLAY';
const _pidProperty = '_NET_WM_PID';

class GamescopeCompositor implements CompositorPort {
  /// [x11] : session principale (racine de la base layer, fenêtre du
  /// launcher). [applicationSessions] : autres serveurs X où des applications
  /// peuvent ouvrir leur fenêtre.
  GamescopeCompositor({
    required X11Session x11,
    List<X11Session> applicationSessions = const [],
    required int launcherPid,
  }) : _sessions = X11SessionGroup(x11, applicationSessions),
       _launcherPid = launcherPid;

  final X11SessionGroup _sessions;
  final int _launcherPid;

  final GamescopeAppIds _appIds = GamescopeAppIds();
  final Map<int, int> _knownPids = {};
  final Set<int> _announced = {};
  int? _currentAppWindow;
  int? _launcherWindowId;

  /// Process and appid of the application presented: a game that replaces
  /// its window (Wine's splash, then the game window) keeps its appid, else
  /// gamescope would go on showing the launcher.
  int? _currentAppPid;
  int? _currentAppId;

  /// Dernier focus et dernière base layer journalisés (changements seuls).
  int? _loggedFocus;
  int? _loggedBaseLayer;

  late final StreamController<CompositorWindowEvent> _windowEvents =
      StreamController<CompositorWindowEvent>.broadcast(
        onListen: _startListening,
        onCancel: _stopListening,
      );
  late final Stream<CompositorWindowEvent> _windowEventStream =
      _windowEvents.stream;
  StreamSubscription<CompositorWindowEvent?>? _eventsSubscription;

  @override
  Stream<CompositorWindowEvent> get onWindow => _windowEventStream;

  void _startListening() {
    if (_eventsSubscription != null || _windowEvents.isClosed) return;
    _eventsSubscription = _sessions.events
        .asyncMap<CompositorWindowEvent?>((event) async {
          try {
            return await _translate(event.$1, event.$2);
          } on X11Exception {
            // Fenêtre disparue entre l'événement et la lecture : ignorée.
            return null;
          }
        })
        .listen((event) {
          if (event != null && !_windowEvents.isClosed) {
            _windowEvents.add(event);
          }
        });
  }

  Future<void> _stopListening() async {
    final pending = _eventsSubscription?.cancel();
    _eventsSubscription = null;
    await pending;
  }

  Future<CompositorWindowEvent?> _translate(int session, X11Event event) async {
    final id = X11SessionGroup.qualify(session, event.window);
    switch (event.kind) {
      case X11EventKind.windowCreated:
        return _opened(id);
      case X11EventKind.windowDestroyed:
        if (_launcherWindowId == id) _launcherWindowId = null;
        if (!_announced.remove(id)) return null;
        _appIds.remove(id);
        final pid = _knownPids.remove(id);
        if (_currentAppWindow == id) {
          // Une autre fenêtre de l'application (même appid) prend le relais :
          // le frontend qui reste quand le jeu se ferme, par exemple.
          final appId = _currentAppId;
          _currentAppWindow = appId == null ? null : _appIds.windowOf(appId);
        }
        Log.gamescope.info('window closed: id=$id pid=$pid');
        return CompositorWindowEvent(
          CompositorWindowChange.closed,
          CompositorWindow(id: id, pid: pid),
        );
      case X11EventKind.propertyChanged:
        if (event.window == _sessions[session].rootWindow) {
          // Seule la racine principale porte le focus gamescope.
          if (session != 0 || event.property != _focusedWindowProperty) {
            return null;
          }
          final focused = await _sessions.read(id, _focusedWindowProperty);
          if (focused == null || focused.isEmpty) return null;
          // L'id X focalisé peut appartenir à n'importe quel serveur : on ne
          // retient que les fenêtres connues. Un xid inconnu est ignoré (pas
          // de faux id de session 0) ; en cas de collision entre serveurs, la
          // session principale l'emporte.
          final matches =
              _knownPids.keys
                  .where(
                    (known) => X11SessionGroup.xidOf(known) == focused.first,
                  )
                  .toList()
                ..sort();
          if (matches.isEmpty) return null;
          final window = matches.first;
          if (_loggedFocus != window) {
            _loggedFocus = window;
            Log.gamescope.info(
              'focus: window=$window pid=${_knownPids[window]} '
              'appid=${_appIds[window]}',
            );
          }
          return CompositorWindowEvent(
            CompositorWindowChange.focused,
            CompositorWindow(id: window, pid: _knownPids[window]),
          );
        }
        if (event.property == _pidProperty && !_announced.contains(id)) {
          return _opened(id);
        }
        return null;
    }
  }

  /// `opened` n'est émis qu'une fois le PID connu (il est posé après la
  /// création de la fenêtre).
  Future<CompositorWindowEvent?> _opened(int id) async {
    if (_announced.contains(id)) return null;
    final int? pid;
    try {
      pid = await _pidOf(id);
    } on X11Exception {
      // Transient window destroyed before its PID could be read.
      return null;
    }
    if (pid == null) return null;
    final appId = _currentAppId;
    if (appId != null && pid == _currentAppPid && _appIds[id] == null) {
      try {
        await _sessions.write(id, _appIdProperty, [appId]);
      } on X11Exception {
        return null;
      }
      _appIds[id] = appId;
      _currentAppWindow = id;
      Log.gamescope.info(
        'window $id replaces the presented one: reuses appid $appId',
      );
    }
    if (_announced.contains(id)) return null;
    _knownPids[id] = pid;
    _announced.add(id);
    Log.gamescope.info('window opened: id=$id pid=$pid');
    return CompositorWindowEvent(
      CompositorWindowChange.opened,
      CompositorWindow(id: id, pid: pid),
    );
  }

  Future<int?> _pidOf(int window) async {
    final values = await _sessions.read(window, _pidProperty);
    return values == null || values.isEmpty ? null : values.first;
  }

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) => _guard(() async {
    for (var i = 0; i < _sessions.length; i++) {
      for (final window in await _sessions[i].listWindows()) {
        final pid = window.pid;
        if (pid == null || !pids.contains(pid)) continue;
        final id = X11SessionGroup.qualify(i, window.id);
        try {
          await _ensureAppId(id);
        } on X11Exception {
          // Transient window (e.g. Qt/GLX probe) vanished between listWindows
          // and tagging: skip it instead of aborting the launch.
          continue;
        }
        _knownPids[id] = pid;
        _announced.add(id);
        return CompositorWindow(id: id, pid: pid);
      }
    }
    return null;
  });

  @override
  Future<void> presentApplication(int windowId, {required bool fullscreen}) =>
      // Gamescope affiche toujours la fenêtre en plein écran : [fullscreen]
      // n'a pas de sens ici.
      _guard(() async {
        final appId = await _ensureAppId(windowId);
        _currentAppWindow = windowId;
        _currentAppPid = _knownPids[windowId];
        _currentAppId = appId;
        await _setBaseLayer(appId);
      });

  /// Gamescope affiche, parmi les fenêtres de l'appid de la base layer, la
  /// plus récemment affichée : donner l'appid de l'application suffit, sans
  /// toucher à la base layer (le Guide reste affiché s'il est ouvert).
  @override
  Future<void> adoptApplicationWindow(int windowId) => _guard(() async {
    final appId = _currentAppId;
    if (appId == null) {
      throw const CompositorException('gamescope: no application presented');
    }
    if (_appIds[windowId] != appId) {
      await _sessions.write(windowId, _appIdProperty, [appId]);
      _appIds[windowId] = appId;
    }
    _currentAppWindow = windowId;
    Log.gamescope.info('window adopted: id=$windowId appid=$appId');
  });

  @override
  Future<void> showApplication(int? windowId) => _guard(() async {
    final target = windowId ?? _currentAppWindow;
    if (target == null) {
      throw const CompositorException(
        'gamescope: no application window to show',
      );
    }
    _currentAppWindow = target;
    await _setBaseLayer(await _ensureAppId(target));
  });

  @override
  Future<void> showLauncher() => _guard(() async {
    var target = _launcherWindowId;
    if (target != null) {
      try {
        await _sessions.write(target, _appIdProperty, [gamescopeLauncherAppId]);
      } on X11Exception {
        // Fenêtre détruite avant l'événement : on la recherche à nouveau.
        _launcherWindowId = target = null;
      }
    }
    if (target == null) {
      var found = false;
      for (final window in await _sessions.primary.listWindows()) {
        if (window.pid != _launcherPid) continue;
        // La fenêtre Guide (overlay) ne doit pas porter d'appid de jeu.
        final id = X11SessionGroup.qualify(0, window.id);
        if (await _sessions.read(id, _overlayProperty) != null) continue;
        await _sessions.write(id, _appIdProperty, [gamescopeLauncherAppId]);
        _launcherWindowId ??= id;
        found = true;
      }
      if (!found) {
        Log.gamescope.warning(
          'showLauncher: launcher window (pid $_launcherPid) not found',
        );
        throw const CompositorException('gamescope: launcher window not found');
      }
    }
    await _setBaseLayer(gamescopeLauncherAppId);
  });

  /// Sans effet : l'écran n'est éteint que par le launcher, qui le rallume
  /// lui-même (`features/idle/`).
  @override
  Future<void> wakeDisplay() async {}

  /// Indique si l'injection clavier synthétique est disponible sur la session
  /// X11 de l'application en cours (ou la session principale si aucune n'est
  /// connue).
  Future<bool> supportsKeyInjection() =>
      _guard(() => _sessions.supportsKeyInjection(_currentAppWindow ?? 0));

  /// Injecte un appui puis un relâchement de touche dans la session X11 de
  /// l'application en cours (ou la session principale si aucune n'est connue).
  Future<void> sendKeysym(int keysym) =>
      _guard(() => _sessions.sendKeysym(_currentAppWindow ?? 0, keysym));

  @override
  Future<void> close() async {
    await _stopListening();
    await _windowEvents.close();
    await _sessions.close();
  }

  Future<void> _setBaseLayer(int appId) async {
    final primary = _sessions.primary;
    await primary.writeCardinals(primary.rootWindow, _baselineProperty, [
      appId,
    ]);
    if (_loggedBaseLayer != appId) {
      _loggedBaseLayer = appId;
      Log.gamescope.info(
        'baselayer -> appid $appId'
        '${appId == gamescopeLauncherAppId ? ' (launcher)' : ''}',
      );
    }
  }

  /// Garde l'appid existant (jeu Steam) ou en attribue un nouveau.
  Future<int> _ensureAppId(int window) async {
    final known = _appIds[window];
    if (known != null) return known;
    final existing = await _sessions.read(window, _appIdProperty);
    if (existing != null && existing.isNotEmpty) {
      Log.gamescope.info(
        'window $window keeps its own appid ${existing.first}',
      );
      return _appIds[window] = existing.first;
    }
    final appId = _appIds.allocate();
    await _sessions.write(window, _appIdProperty, [appId]);
    Log.gamescope.info('window $window gets appid $appId');
    return _appIds[window] = appId;
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on X11Exception catch (e) {
      Log.gamescope.warning('X11 error: ${e.message}');
      throw CompositorException('gamescope: ${e.message}');
    }
  }
}
