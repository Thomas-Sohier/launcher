// Native Mini-OSD contract and `switch-launcherd` IPC implementation.
//
// Keeps level and battery alert rendering behind a replaceable port so the
// launcher falls back cleanly to Flutter widgets on unsupported platforms,
// when `switch-launcherd` is not running, or when the daemon's Wayland OSD is
// unavailable.

import 'dart:async';

import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd_provider.dart';

/// Factory creating a [DaemonClient] bound to [socketPath] (overridable in
/// tests to avoid real Unix sockets).
typedef NativeOsdClientFactory =
    Future<DaemonClient> Function(String socketPath);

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

  DaemonClient? _client;
  Future<DaemonClient?>? _connectInFlight;
  bool _disposed = false;

  @override
  bool get isAvailable => !_disposed && socketPath.isNotEmpty;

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
    final client = await _ensureConnected();
    if (client == null || _disposed) return false;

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
      await _resetClient(client);
      return false;
    }
  }

  Future<DaemonClient?> _ensureConnected() async {
    if (_disposed) return null;
    final existing = _client;
    if (existing != null) {
      if (existing.isConnected) return existing;
      await _resetClient(existing);
    }

    final inFlight = _connectInFlight;
    if (inFlight != null) return inFlight;

    final future = _connectAndHello();
    _connectInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_connectInFlight, future)) {
        _connectInFlight = null;
      }
    }
  }

  Future<DaemonClient?> _connectAndHello() async {
    DaemonClient? client;
    try {
      client = await _clientFactory(socketPath);
      if (_disposed) {
        await client.dispose();
        return null;
      }
      await client.connect();
      if (_disposed) {
        await client.dispose();
        return null;
      }
      await client.sendHello(clientName: clientName);
      if (_disposed) {
        await client.dispose();
        return null;
      }
      _client = client;
      Log.app.fine('native OSD: connected to switch-launcherd ($socketPath)');
      return client;
    } on Object catch (error) {
      Log.app.fine(
        'native OSD: daemon unavailable at $socketPath; '
        'falling back to Flutter OSD',
        error,
      );
      if (client != null) {
        await _disposeQuietly(client);
      }
      return null;
    }
  }

  Future<void> _resetClient(DaemonClient client) async {
    if (identical(_client, client)) {
      _client = null;
    }
    await _disposeQuietly(client);
  }

  Future<void> _disposeQuietly(DaemonClient client) async {
    try {
      await client.dispose();
    } on Object catch (error) {
      Log.app.fine('native OSD: error disposing client', error);
    }
  }

  /// Releases the cached IPC client, if any.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final client = _client;
    _client = null;
    if (client != null) {
      await _disposeQuietly(client);
    }
  }
}
