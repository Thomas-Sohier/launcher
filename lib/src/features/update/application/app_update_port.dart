// Contract for checking, installing, and restarting after a launcher update.
// Nothing above this layer knows about GitHub, tar, SHA-256 files, or systemd.

import 'package:switch_launcher/src/features/update/models/app_update.dart';

/// A self-update operation could not be completed.
class AppUpdateException implements Exception {
  const AppUpdateException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

/// Checks for newer releases, installs an update in place, and restarts the
/// launcher into the new build.
abstract interface class AppUpdatePort {
  /// False when this installation cannot update itself in place.
  bool get isSupported;

  /// Returns the latest release if it is newer than [currentVersion], or `null`
  /// when already up to date. Throws [AppUpdateException] on failure.
  Future<AvailableUpdate?> checkLatest(String currentVersion);

  /// Downloads, verifies, and installs [update] in place.
  /// Reports stage transitions and optional fractional progress via [onProgress].
  /// Throws [AppUpdateException] on failure.
  Future<void> install(
    AvailableUpdate update, {
    void Function(UpdateInstallStage stage, double? progress)? onProgress,
  });

  /// Restarts the active launcher session to run the newly installed build.
  /// Throws [AppUpdateException] on failure.
  Future<void> restart();

  /// Confirms that the running installation booted healthily so session
  /// supervision can clear any pending update rollback markers.
  /// Best-effort: never throws.
  Future<void> confirmBootHealthy();
}

/// Inert backend for platforms or installations without self-update support.
class UnsupportedAppUpdate implements AppUpdatePort {
  const UnsupportedAppUpdate();

  static const _error = AppUpdateException(
    'Updates are not available on this installation',
  );

  @override
  bool get isSupported => false;

  @override
  Future<AvailableUpdate?> checkLatest(String currentVersion) async =>
      throw _error;

  @override
  Future<void> install(
    AvailableUpdate update, {
    void Function(UpdateInstallStage stage, double? progress)? onProgress,
  }) async => throw _error;

  @override
  Future<void> restart() async => throw _error;

  @override
  Future<void> confirmBootHealthy() async {}
}
