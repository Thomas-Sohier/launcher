// Contract for reading live system performance telemetry.

import 'package:switch_launcher/src/features/monitor/models/system_telemetry.dart';

abstract interface class SystemMonitorPort {
  /// Returns the latest system telemetry snapshot, or null when unsupported.
  Future<SystemTelemetry?> read();

  void reset();
}

/// Fallback when live telemetry is unavailable on the current platform.
class UnsupportedSystemMonitor implements SystemMonitorPort {
  const UnsupportedSystemMonitor();

  @override
  Future<SystemTelemetry?> read() async => null;

  @override
  void reset() {}
}
