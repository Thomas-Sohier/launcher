// Implémentation gamescope de [CompositorPort], au-dessus d'un [X11Session].
//
// Gamescope n'a pas de commandes de fenêtrage : il affiche, en plein écran, la
// fenêtre dont la propriété `STEAM_GAME` correspond au premier appid de la
// propriété `GAMESCOPECTRL_BASELAYER_APPID` de la racine. On donne donc à
// chaque application et au launcher un appid propre, puis on bascule la liste.
// Seul endroit qui connaît ces atomes.

import 'dart:async';

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';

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

class GamescopeCompositor implements CompositorPort {
  GamescopeCompositor({required X11Session x11, required int launcherPid})
    : _x11 = x11,
      _launcherPid = launcherPid;

  final X11Session _x11;
  final int _launcherPid;

  int _nextAppId = gamescopeLauncherAppId + 1;
  final Map<int, int> _appIds = {};
  final Map<int, int> _knownPids = {};
  final Set<int> _announced = {};
  int? _currentAppWindow;

  @override
  Stream<CompositorWindowEvent> get onWindow => _x11.events
      .asyncMap<CompositorWindowEvent?>((event) async {
        try {
          return await _translate(event);
        } on X11Exception {
          // Fenêtre disparue entre l'événement et la lecture : ignorée.
          return null;
        }
      })
      .where((event) => event != null)
      .cast<CompositorWindowEvent>();

  Future<CompositorWindowEvent?> _translate(X11Event event) async {
    final id = event.window;
    switch (event.kind) {
      case X11EventKind.windowCreated:
        return _opened(id);
      case X11EventKind.windowDestroyed:
        if (!_announced.remove(id)) return null;
        _appIds.remove(id);
        final pid = _knownPids.remove(id);
        if (_currentAppWindow == id) _currentAppWindow = null;
        return CompositorWindowEvent(
          CompositorWindowChange.closed,
          CompositorWindow(id: id, pid: pid),
        );
      case X11EventKind.propertyChanged:
        if (id == _x11.rootWindow) {
          if (event.property != _focusedWindowProperty) return null;
          final focused = await _x11.readCardinals(id, _focusedWindowProperty);
          if (focused == null || focused.isEmpty) return null;
          final window = focused.first;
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
    return CompositorWindowEvent(
      CompositorWindowChange.opened,
      CompositorWindow(id: id, pid: pid),
    );
  }

  Future<int?> _pidOf(int window) async {
    final values = await _x11.readCardinals(window, _pidProperty);
    return values == null || values.isEmpty ? null : values.first;
  }

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) => _guard(() async {
    for (final window in await _x11.listWindows()) {
      final pid = window.pid;
      if (pid == null || !pids.contains(pid)) continue;
      _knownPids[window.id] = pid;
      await _ensureAppId(window.id);
      return CompositorWindow(id: window.id, pid: pid);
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
        await _setBaseLayer(appId);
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
      if (await _x11.readCardinals(window.id, _overlayProperty) != null) {
        continue;
      }
      await _x11.writeCardinals(window.id, _appIdProperty, [
        gamescopeLauncherAppId,
      ]);
      found = true;
    }
    if (!found) {
      throw const CompositorException('gamescope: launcher window not found');
    }
    await _setBaseLayer(gamescopeLauncherAppId);
  });

  /// Gamescope rallume l'écran lui-même (pas de DPMS côté client) : sans effet.
  @override
  Future<void> wakeDisplay() async {}

  @override
  Future<void> close() => _x11.close();

  Future<void> _setBaseLayer(int appId) =>
      _x11.writeCardinals(_x11.rootWindow, _baselineProperty, [appId]);

  /// Garde l'appid existant (jeu Steam) ou en attribue un nouveau.
  Future<int> _ensureAppId(int window) async {
    final known = _appIds[window];
    if (known != null) return known;
    final existing = await _x11.readCardinals(window, _appIdProperty);
    if (existing != null && existing.isNotEmpty) {
      return _appIds[window] = existing.first;
    }
    final appId = _allocateAppId();
    await _x11.writeCardinals(window, _appIdProperty, [appId]);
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
      throw CompositorException('gamescope: ${e.message}');
    }
  }
}
