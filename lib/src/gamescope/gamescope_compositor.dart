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
// principale. Les identifiants de fenêtre X pouvant coïncider d'un serveur à
// l'autre, l'identifiant exposé qualifie l'id X par l'index de session.

import 'dart:async';

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Appid du launcher et début de la plage attribuée aux applications.
///
/// Les vrais appids Steam sont de petits entiers (millions) et ceux des
/// raccourcis non-Steam portent le bit 31 (`>= 0x80000000`). La plage
/// `0x7F000000..0x7FFFFFFF` est entre les deux : aucune collision possible.
const int gamescopeLauncherAppId = 0x7F000000;

/// Dernier appid attribuable avant de reboucler sur le premier.
const int gamescopeLastAppId = 0x7FFFFFFF;

const _baselineProperty = 'GAMESCOPECTRL_BASELAYER_APPID';
const _focusedWindowProperty = 'GAMESCOPE_FOCUSED_WINDOW';
const _appIdProperty = 'STEAM_GAME';
const _overlayProperty = 'STEAM_OVERLAY';
const _pidProperty = '_NET_WM_PID';

/// Index de session dans les bits hauts, id X (29 bits) dans les bas.
const _sessionShift = 32;
const _xidMask = (1 << _sessionShift) - 1;

class GamescopeCompositor implements CompositorPort {
  /// [x11] : session principale (racine de la base layer, fenêtre du
  /// launcher). [applicationSessions] : autres serveurs X où des applications
  /// peuvent ouvrir leur fenêtre.
  GamescopeCompositor({
    required X11Session x11,
    List<X11Session> applicationSessions = const [],
    required int launcherPid,
  }) : _x11 = x11,
       _sessions = [x11, ...applicationSessions],
       _launcherPid = launcherPid;

  final X11Session _x11;
  final List<X11Session> _sessions;
  final int _launcherPid;

  int _nextAppId = gamescopeLauncherAppId + 1;
  final Map<int, int> _appIds = {};
  final Map<int, int> _knownPids = {};
  final Set<int> _announced = {};
  int? _currentAppWindow;

  /// Process and appid of the application presented: a game that replaces
  /// its window (Wine's splash, then the game window) keeps its appid, else
  /// gamescope would go on showing the launcher.
  int? _currentAppPid;
  int? _currentAppId;

  /// Dernier focus et dernière base layer journalisés (changements seuls).
  int? _loggedFocus;
  int? _loggedBaseLayer;

  static int _qualify(int session, int xid) => (session << _sessionShift) | xid;

  /// Seul décodage d'un identifiant qualifié.
  (X11Session, int) _decode(int id) =>
      (_sessions[id >> _sessionShift], id & _xidMask);

  Future<List<int>?> _read(int id, String property) {
    final (session, xid) = _decode(id);
    return session.readCardinals(xid, property);
  }

  Future<void> _write(int id, String property, List<int> values) {
    final (session, xid) = _decode(id);
    return session.writeCardinals(xid, property, values);
  }

  StreamController<(int, X11Event)>? _merged;
  final List<StreamSubscription<X11Event>> _subscriptions = [];

  /// Flux fusionné des sessions, créé une seule fois (fermé par [close]).
  Stream<(int, X11Event)> get _events {
    final existing = _merged;
    if (existing != null) return existing.stream;
    late StreamController<(int, X11Event)> merged;
    merged = StreamController<(int, X11Event)>.broadcast(
      onListen: () {
        for (var i = 0; i < _sessions.length; i++) {
          _subscriptions.add(
            _sessions[i].events.listen((e) => merged.add((i, e))),
          );
        }
      },
      onCancel: () async {
        final pending = List.of(_subscriptions);
        _subscriptions.clear();
        for (final subscription in pending) {
          await subscription.cancel();
        }
      },
    );
    _merged = merged;
    return merged.stream;
  }

  @override
  Stream<CompositorWindowEvent> get onWindow => _events
      .asyncMap<CompositorWindowEvent?>((event) async {
        try {
          return await _translate(event.$1, event.$2);
        } on X11Exception {
          // Fenêtre disparue entre l'événement et la lecture : ignorée.
          return null;
        }
      })
      .where((event) => event != null)
      .cast<CompositorWindowEvent>();

  Future<CompositorWindowEvent?> _translate(int session, X11Event event) async {
    final id = _qualify(session, event.window);
    switch (event.kind) {
      case X11EventKind.windowCreated:
        return _opened(id);
      case X11EventKind.windowDestroyed:
        if (!_announced.remove(id)) return null;
        _appIds.remove(id);
        final pid = _knownPids.remove(id);
        if (_currentAppWindow == id) {
          // Une autre fenêtre de l'application (même appid) prend le relais :
          // le frontend qui reste quand le jeu se ferme, par exemple.
          final appId = _currentAppId;
          _currentAppWindow = appId == null
              ? null
              : _appIds.entries
                    .where((e) => e.value == appId)
                    .map((e) => e.key)
                    .lastOrNull;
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
          final focused = await _read(id, _focusedWindowProperty);
          if (focused == null || focused.isEmpty) return null;
          // L'id X focalisé peut appartenir à n'importe quel serveur : on ne
          // retient que les fenêtres connues. Un xid inconnu est ignoré (pas
          // de faux id de session 0) ; en cas de collision entre serveurs, la
          // session principale l'emporte.
          final matches =
              _knownPids.keys
                  .where((known) => known & _xidMask == focused.first)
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
    final pid = await _pidOf(id);
    if (pid == null) return null;
    _knownPids[id] = pid;
    _announced.add(id);
    Log.gamescope.info('window opened: id=$id pid=$pid');
    final appId = _currentAppId;
    if (appId != null && pid == _currentAppPid && _appIds[id] == null) {
      await _write(id, _appIdProperty, [appId]);
      _appIds[id] = appId;
      _currentAppWindow = id;
      Log.gamescope.info(
        'window $id replaces the presented one: reuses appid $appId',
      );
    }
    return CompositorWindowEvent(
      CompositorWindowChange.opened,
      CompositorWindow(id: id, pid: pid),
    );
  }

  Future<int?> _pidOf(int window) async {
    final values = await _read(window, _pidProperty);
    return values == null || values.isEmpty ? null : values.first;
  }

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) => _guard(() async {
    for (var i = 0; i < _sessions.length; i++) {
      for (final window in await _sessions[i].listWindows()) {
        final pid = window.pid;
        if (pid == null || !pids.contains(pid)) continue;
        final id = _qualify(i, window.id);
        _knownPids[id] = pid;
        await _ensureAppId(id);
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
      await _write(windowId, _appIdProperty, [appId]);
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
    var found = false;
    for (final window in await _x11.listWindows()) {
      if (window.pid != _launcherPid) continue;
      // La fenêtre Guide (overlay) ne doit pas porter d'appid de jeu.
      final id = _qualify(0, window.id);
      if (await _read(id, _overlayProperty) != null) continue;
      await _write(id, _appIdProperty, [gamescopeLauncherAppId]);
      found = true;
    }
    if (!found) {
      Log.gamescope.warning(
        'showLauncher: launcher window (pid $_launcherPid) not found',
      );
      throw const CompositorException('gamescope: launcher window not found');
    }
    await _setBaseLayer(gamescopeLauncherAppId);
  });

  /// Gamescope rallume l'écran lui-même (pas de DPMS côté client) : sans effet.
  @override
  Future<void> wakeDisplay() async {}

  @override
  Future<void> close() async {
    final merged = _merged;
    _merged = null;
    final pending = List.of(_subscriptions);
    _subscriptions.clear();
    for (final subscription in pending) {
      await subscription.cancel();
    }
    if (merged != null && !merged.isClosed) await merged.close();
    for (final session in _sessions) {
      await session.close();
    }
  }

  Future<void> _setBaseLayer(int appId) async {
    await _x11.writeCardinals(_x11.rootWindow, _baselineProperty, [appId]);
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
    final existing = await _read(window, _appIdProperty);
    if (existing != null && existing.isNotEmpty) {
      Log.gamescope.info(
        'window $window keeps its own appid ${existing.first}',
      );
      return _appIds[window] = existing.first;
    }
    final appId = _allocateAppId();
    await _write(window, _appIdProperty, [appId]);
    Log.gamescope.info('window $window gets appid $appId');
    return _appIds[window] = appId;
  }

  int _allocateAppId() {
    final inUse = _appIds.values.toSet();
    for (var i = 0; i <= gamescopeLastAppId - gamescopeLauncherAppId; i++) {
      final candidate = _nextAppId;
      _nextAppId = candidate >= gamescopeLastAppId
          ? gamescopeLauncherAppId + 1
          : candidate + 1;
      if (!inUse.contains(candidate)) return candidate;
    }
    throw const CompositorException('gamescope: no free appid');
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
