// Contract for probing the host's runtime backends and system health.
//
// Platform selection happens exclusively in `providers/diagnostics_providers.dart`.

import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';

/// Runs asynchronous diagnostics against the host's backends and resources.
abstract interface class SystemHealthPort {
  /// Never throws on expected missing services: unavailable or failing checks
  /// are reported as [HealthCheckItem] entries with their [HealthStatus].
  Future<List<HealthCheckItem>> runChecks();
}

/// Fallback for platforms without a system health backend.
class UnsupportedSystemHealth implements SystemHealthPort {
  const UnsupportedSystemHealth();

  @override
  Future<List<HealthCheckItem>> runChecks() async => const [];
}
