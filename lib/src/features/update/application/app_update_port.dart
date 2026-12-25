// Contract for checking, installing, and restarting after a launcher update.
// Nothing above this layer knows about GitHub, tar, SHA-256 files, or systemd.

import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';

/// A self-update operation could not be completed.
class AppUpdateException implements Exception {
  const AppUpdateException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

/// Checks for newer releases, installs an update, and restarts the launcher
/// into the new build.
abstract interface class AppUpdatePort {
  /// False when this installation cannot update itself.
  bool get isSupported;

  /// Why [isSupported] is false, in English (translated by the UI).
  String get unsupportedMessage;

  /// Returns the newest release of [channel] if it is newer than
  /// [currentVersion], or `null` when already up to date. Throws
  /// [AppUpdateException] on failure.
  Future<AvailableUpdate?> checkLatest(
    String currentVersion, {
    UpdateChannel channel = UpdateChannel.stable,
  });

  /// Downloads, verifies, and installs [update] beside the running version.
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

  /// The version session supervision rolled back from, if any.
  /// Best-effort: never throws.
  Future<String?> rolledBackVersion();
}

/// Inert backend for platforms or installations without self-update support.
class UnsupportedAppUpdate implements AppUpdatePort {
  const UnsupportedAppUpdate();

  static const _message = 'Updates are not available on this installation';
  static const _error = AppUpdateException(_message);

  @override
  bool get isSupported => false;

  @override
  String get unsupportedMessage => _message;

  @override
  Future<AvailableUpdate?> checkLatest(
    String currentVersion, {
    UpdateChannel channel = UpdateChannel.stable,
  }) async => throw _error;

  @override
  Future<void> install(
    AvailableUpdate update, {
    void Function(UpdateInstallStage stage, double? progress)? onProgress,
  }) async => throw _error;

  @override
  Future<void> restart() async => throw _error;

  @override
  Future<void> confirmBootHealthy() async {}

  @override
  Future<String?> rolledBackVersion() async => null;
}
