// Linux: holds an `org.freedesktop.ScreenSaver` inhibition (KDE, GNOME and
// most desktops) while the controller is in use, and releases it [hold] after
// the last input so the desktop's own dim/off timers apply again.
//
// `SimulateUserActivity` was tried first on the Legion Go: KDE on Wayland
// ignores it, the screen stayed off. An inhibition is what games use.

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/features/idle/application/screen_idle_port.dart';

/// The D-Bus side, injectable so tests never open a bus.
abstract interface class ScreenSaverInhibitor {
  /// A cookie, or null when no screen saver service answers.
  Future<int?> inhibit();

  Future<void> release(int cookie);

  Future<void> close();
}

typedef IdleTimerFactory = Timer Function(Duration, void Function());

class LinuxScreenIdle implements ScreenIdlePort {
  LinuxScreenIdle({
    ScreenSaverInhibitor? inhibitor,
    DBusHub? hub,
    this.hold = const Duration(seconds: 60),
    IdleTimerFactory? timer,
  }) : _inhibitor = inhibitor ?? DBusScreenSaverInhibitor(hub: hub),
       _timer = timer ?? Timer.new;

  /// How long the screen stays awake after the last input.
  final Duration hold;

  final ScreenSaverInhibitor _inhibitor;
  final IdleTimerFactory _timer;
  Timer? _releaseTimer;
  Future<int?>? _cookie;
  bool _unavailable = false;
  bool _disposed = false;

  @override
  void reportActivity() {
    if (_disposed || _unavailable) return;
    _releaseTimer?.cancel();
    _releaseTimer = _timer(hold, () => unawaited(_release()));
    _cookie ??= _acquire();
  }

  Future<int?> _acquire() async {
    try {
      final cookie = await _inhibitor.inhibit();
      // No service on this host (gamescope session): stop asking.
      if (cookie == null) _unavailable = true;
      return cookie;
    } on Object {
      _unavailable = true;
      return null;
    }
  }

  Future<void> _release() async {
    final pending = _cookie;
    _cookie = null;
    final cookie = await pending;
    if (cookie == null) return;
    try {
      await _inhibitor.release(cookie);
    } on Object {
      // The service left with its inhibitions: nothing to give back.
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _releaseTimer?.cancel();
    await _release();
    try {
      await _inhibitor.close();
    } on Object {
      // Bus already gone.
    }
  }
}

/// Session bus `org.freedesktop.ScreenSaver`. The inhibition is bound to the
/// connection: one client lives as long as the backend, so a crash releases
/// it too.
class DBusScreenSaverInhibitor implements ScreenSaverInhibitor {
  DBusScreenSaverInhibitor({DBusHub? hub}) : _hub = hub;

  final DBusHub? _hub;
  DBusClient? _client;

  DBusRemoteObject get _object {
    final hub = _hub;
    final client = hub != null
        ? (hub.session ?? (throw StateError('Session D-Bus unavailable')))
        : (_client ??= DBusClient.session());
    return DBusRemoteObject(
      client,
      name: 'org.freedesktop.ScreenSaver',
      path: DBusObjectPath('/org/freedesktop/ScreenSaver'),
    );
  }

  @override
  Future<int?> inhibit() async {
    try {
      final reply = await _object.callMethod(
        'org.freedesktop.ScreenSaver',
        'Inhibit',
        const [DBusString('switch_launcher'), DBusString('Controller in use')],
        replySignature: DBusSignature('u'),
      );
      return reply.returnValues.single.asUint32();
    } on DBusMethodResponseException {
      return null;
    }
  }

  @override
  Future<void> release(int cookie) => _object.callMethod(
    'org.freedesktop.ScreenSaver',
    'UnInhibit',
    [DBusUint32(cookie)],
    replySignature: DBusSignature(''),
  );

  @override
  Future<void> close() async => _client?.close();
}
