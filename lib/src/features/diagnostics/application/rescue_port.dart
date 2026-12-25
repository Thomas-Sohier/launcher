// Contract for rescue & recovery actions (controller reset, force-stopping
// Steam, exporting a configuration/state backup).

import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';

export 'package:switch_launcher/src/features/diagnostics/models/health_check.dart'
    show BackupResult;

/// Typed failure thrown by [RescuePort] implementations.
class RescueException implements Exception {
  const RescueException(this.message);

  /// Translatable English error key or concise system reason.
  final String message;

  @override
  String toString() => message;
}

/// Recovery actions exposed under Settings › System › Diagnostics.
abstract interface class RescuePort {
  /// Whether rescue actions are available on this platform.
  bool get isSupported;

  /// Re-initialises the active controller backend (e.g. InputPlumber composite
  /// device refresh + target/profile/intercept mode re-application).
  Future<void> resetController();

  /// Sends SIGTERM to any running `steam` process.
  ///
  /// Returns `true` if Steam was running and signalled, `false` if no `steam`
  /// process was running. Throws [RescueException] on failure.
  Future<bool> forceStopSteam();

  /// Copies existing launcher configuration and state files (excluding artwork
  /// caches) into a timestamped backup directory.
  Future<BackupResult> exportConfigBackup();
}

/// Fallback for platforms without rescue actions.
class UnsupportedRescue implements RescuePort {
  const UnsupportedRescue();

  static const _unsupportedMessage =
      'Rescue actions are not available on this platform';

  @override
  bool get isSupported => false;

  @override
  Future<void> resetController() async =>
      throw const RescueException(_unsupportedMessage);

  @override
  Future<bool> forceStopSteam() async =>
      throw const RescueException(_unsupportedMessage);

  @override
  Future<BackupResult> exportConfigBackup() async =>
      throw const RescueException(_unsupportedMessage);
}
