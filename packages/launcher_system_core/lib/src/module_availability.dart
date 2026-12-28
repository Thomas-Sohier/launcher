// Structured availability reporting for system capability modules.

import 'package:meta/meta.dart';

/// Describes whether a system capability module is usable on this host.
@immutable
sealed class ModuleAvailability {
  const ModuleAvailability();
}

/// The module is available and ready to use.
final class ModuleAvailable extends ModuleAvailability {
  const ModuleAvailable();

  @override
  bool operator ==(Object other) => other is ModuleAvailable;

  @override
  int get hashCode => (ModuleAvailable).hashCode;

  @override
  String toString() => 'ModuleAvailable()';
}

/// The module cannot be used on this host because of [reason].
final class ModuleUnavailable extends ModuleAvailability {
  const ModuleUnavailable(this.reason);

  final UnavailabilityReason reason;

  @override
  bool operator ==(Object other) =>
      other is ModuleUnavailable && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'ModuleUnavailable($reason)';
}

/// Why a system capability module is unavailable.
@immutable
sealed class UnavailabilityReason {
  const UnavailabilityReason();
}

/// A required executable was not found in `PATH`.
final class MissingBinary extends UnavailabilityReason {
  const MissingBinary(this.binary);

  final String binary;

  @override
  bool operator ==(Object other) =>
      other is MissingBinary && other.binary == binary;

  @override
  int get hashCode => Object.hash(MissingBinary, binary);

  @override
  String toString() => 'MissingBinary($binary)';
}

/// A required D-Bus service is not reachable on the bus.
final class MissingDbusService extends UnavailabilityReason {
  const MissingDbusService(this.service);

  final String service;

  @override
  bool operator ==(Object other) =>
      other is MissingDbusService && other.service == service;

  @override
  int get hashCode => Object.hash(MissingDbusService, service);

  @override
  String toString() => 'MissingDbusService($service)';
}

/// Expected hardware or kernel sysfs attributes are absent.
final class UnsupportedHardware extends UnavailabilityReason {
  const UnsupportedHardware(this.detail);

  final String detail;

  @override
  bool operator ==(Object other) =>
      other is UnsupportedHardware && other.detail == detail;

  @override
  int get hashCode => Object.hash(UnsupportedHardware, detail);

  @override
  String toString() => 'UnsupportedHardware($detail)';
}

/// The current operating system does not support this capability.
final class UnsupportedPlatform extends UnavailabilityReason {
  const UnsupportedPlatform();

  @override
  bool operator ==(Object other) => other is UnsupportedPlatform;

  @override
  int get hashCode => (UnsupportedPlatform).hashCode;

  @override
  String toString() => 'UnsupportedPlatform()';
}

/// The required device node or sysfs file is not readable/writable.
final class PermissionDenied extends UnavailabilityReason {
  const PermissionDenied(this.detail);

  final String detail;

  @override
  bool operator ==(Object other) =>
      other is PermissionDenied && other.detail == detail;

  @override
  int get hashCode => Object.hash(PermissionDenied, detail);

  @override
  String toString() => 'PermissionDenied($detail)';
}
