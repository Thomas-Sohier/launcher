// Native Mini-OSD contract and `switch-launcherd` IPC implementation.
//
// Keeps level and battery alert rendering behind a replaceable port so the
// launcher falls back cleanly to Flutter widgets on unsupported platforms,
// when `switch-launcherd` is not running, or when the daemon's Wayland OSD is
// unavailable.

import 'dart:async';

import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';

/// Factory creating a [DaemonClient] bound to [socketPath] (overridable in
/// tests to avoid real Unix sockets).
typedef NativeOsdClientFactory = DaemonClient Function(String socketPath);

/// Default display durations matching the Flutter OSD and toast layers.
const Duration kDefaultLevelOsdDuration = Duration(milliseconds: 1500);
const Duration kDefaultBatteryAlertDuration = Duration(seconds: 4);

/// Port for delegating lightweight OSD overlays to a native compositor layer.
abstract interface class NativeOsdPort {
  /// Whether a native OSD backend is configured and may accept requests.
  ///
  /// Checked synchronously so callers can keep the existing synchronous Flutter
  /// path when no native OSD is enabled.
  bool get isAvailable;

  /// Requests a native volume or brightness level bar for [value] (`0.0..1.0`).
  ///
  /// Returns `true` when the native layer accepted and displayed the OSD, or
  /// `false` when the caller should fall back to the Flutter indicator.
  Future<bool> showLevel(
    LevelKind kind,
    double value, {
    Duration duration = kDefaultLevelOsdDuration,
  });

  /// Requests a native low-battery alert banner.
  ///
  /// Returns `true` when the native layer accepted and displayed the alert, or
  /// `false` when the caller should fall back to the Flutter notice/toast.
  Future<bool> showBatteryAlert(
    String message, {
    required int percent,
    required bool critical,
    Duration duration = kDefaultBatteryAlertDuration,
  });
}

/// Fallback implementation used when no native OSD backend is configured.
class UnsupportedNativeOsd implements NativeOsdPort {
  const UnsupportedNativeOsd();

  @override
  bool get isAvailable => false;

  @override
  Future<bool> showLevel(
    LevelKind kind,
    double value, {
    Duration duration = kDefaultLevelOsdDuration,
  }) => Future<bool>.value(false);

  @override
  Future<bool> showBatteryAlert(
    String message, {
    required int percent,
    required bool critical,
    Duration duration = kDefaultBatteryAlertDuration,
  }) => Future<bool>.value(false);
}

/// Sends `showOsd` commands to `switch-launcherd` over a lazily opened IPC
/// connection.
class DaemonNativeOsd implements NativeOsdPort {
  DaemonNativeOsd({
    required this.socketPath,
    required NativeOsdClientFactory clientFactory,
    this.clientName = 'switch_launcher_osd',
  }) : _clientFactory = clientFactory;

  final String socketPath;
  final NativeOsdClientFactory _clientFactory;
  final String clientName;

  _Link _link = const _Idle();

  @override
  bool get isAvailable => _link is! _Released && socketPath.isNotEmpty;

  @override
  Future<bool> showLevel(
    LevelKind kind,
    double value, {
    Duration duration = kDefaultLevelOsdDuration,
  }) {
    final osdKind = switch (kind) {
      LevelKind.volume => DaemonOsdKind.volume,
      LevelKind.brightness => DaemonOsdKind.brightness,
    };
    final level = (value.clamp(0.0, 1.0) * 100).round();
    return _sendOsd(
      DaemonOsdRequest(
        kind: osdKind,
        level: level,
        durationMs: duration.inMilliseconds,
      ),
    );
  }

  @override
  Future<bool> showBatteryAlert(
    String message, {
    required int percent,
    required bool critical,
    Duration duration = kDefaultBatteryAlertDuration,
  }) => _sendOsd(
    DaemonOsdRequest(
      kind: DaemonOsdKind.battery,
      level: percent.clamp(0, 100),
      text: message,
      severity: critical ? 'critical' : 'warning',
      durationMs: duration.inMilliseconds,
    ),
  );

  Future<bool> _sendOsd(DaemonOsdRequest request) async {
    if (!isAvailable) return false;
    final client = await _connect();
    if (client == null || _link is _Released) return false;

    try {
      final result = await client.send(DaemonCommand.showOsd(request));
      final shown = result['shown'];
      if (shown is bool) return shown;
      return true;
    } on Object catch (error) {
      Log.app.warning(
        'native OSD: showOsd failed for ${request.kind.name}; '
        'falling back to Flutter OSD',
        error,
      );
      // A newer connection may already have taken its place.
      if (_link case _Open(client: final open) when identical(open, client)) {
        _link = const _Idle();
      }
      await _disposeQuietly(client);
      return false;
    }
  }

  /// The client that has said hello, or `null` when the daemon does not answer.
  /// Opens a connection when there is none left.
  Future<DaemonClient?> _connect() {
    switch (_link) {
      case _Released():
        return Future<DaemonClient?>.value();
      case _Opening(:final ready):
        return ready;
      case _Open(:final client) when client.isConnected:
        return Future<DaemonClient?>.value(client);
      case _Open(:final client):
        unawaited(_disposeQuietly(client));
      case _Idle():
        break;
    }

    final DaemonClient client;
    try {
      client = _clientFactory(socketPath);
    } on Object catch (error) {
      _link = const _Idle();
      _logUnavailable(error);
      return Future<DaemonClient?>.value();
    }
    final ready = _sayHello(client);
    _link = _Opening(client, ready);
    return ready;
  }

  /// [dispose] disposes [client] meanwhile, which fails whichever step is
  /// pending.
  Future<DaemonClient?> _sayHello(DaemonClient client) async {
    try {
      await client.connect();
      await client.sendHello(clientName: clientName);
    } on Object catch (error) {
      _logUnavailable(error);
      await _disposeQuietly(client);
      if (_link is! _Released) _link = const _Idle();
      return null;
    }
    if (_link is _Released) return null;
    _link = _Open(client);
    Log.app.fine('native OSD: connected to switch-launcherd ($socketPath)');
    return client;
  }

  void _logUnavailable(Object error) => Log.app.fine(
    'native OSD: daemon unavailable at $socketPath; '
    'falling back to Flutter OSD',
    error,
  );

  Future<void> _disposeQuietly(DaemonClient client) async {
    try {
      await client.dispose();
    } on Object catch (error) {
      Log.app.fine('native OSD: error disposing client', error);
    }
  }

  /// Releases the IPC client, if any, whether or not it is still connecting.
  Future<void> dispose() async {
    final link = _link;
    _link = const _Released();
    switch (link) {
      case _Opening(:final client) || _Open(:final client):
        await _disposeQuietly(client);
      case _Idle() || _Released():
        break;
    }
  }
}

/// The IPC connection of a [DaemonNativeOsd].
sealed class _Link {
  const _Link();
}

class _Idle extends _Link {
  const _Idle();
}

/// Connecting and saying hello; concurrent requests wait on [ready].
class _Opening extends _Link {
  const _Opening(this.client, this.ready);

  final DaemonClient client;
  final Future<DaemonClient?> ready;
}

class _Open extends _Link {
  const _Open(this.client);

  final DaemonClient client;
}

class _Released extends _Link {
  const _Released();
}
