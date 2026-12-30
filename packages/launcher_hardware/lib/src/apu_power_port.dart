// Contract for APU 3-tier power limits (SPL / sPPT / fPPT) and thermal limit.
//
// Nothing above this layer knows about firmware-attributes sysfs paths or
// `ryzenadj`.

import 'package:meta/meta.dart';

/// Failure when reading or applying APU power or thermal limits.
class ApuPowerException implements Exception {
  const ApuPowerException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Capabilities and safe bounds reported by the host APU power backend.
@immutable
class ApuPowerCapabilities {
  const ApuPowerCapabilities({
    this.supportsSppt = false,
    this.supportsFppt = false,
    this.supportsThermalLimit = false,
    this.minWatts = 5,
    this.maxWatts = 43,
    this.minSplWatts,
    this.maxSplWatts,
    this.minSpptWatts,
    this.maxSpptWatts,
    this.minFpptWatts,
    this.maxFpptWatts,
    this.minTempC = 65,
    this.maxTempC = 95,
  });

  static const unsupported = ApuPowerCapabilities();

  final bool supportsSppt;
  final bool supportsFppt;
  final bool supportsThermalLimit;
  final int minWatts;
  final int maxWatts;
  final int? minSplWatts;
  final int? maxSplWatts;
  final int? minSpptWatts;
  final int? maxSpptWatts;
  final int? minFpptWatts;
  final int? maxFpptWatts;
  final int minTempC;
  final int maxTempC;

  int get effectiveMinSplWatts => minSplWatts ?? minWatts;
  int get effectiveMaxSplWatts => maxSplWatts ?? maxWatts;
  int get effectiveMinSpptWatts => minSpptWatts ?? minWatts;
  int get effectiveMaxSpptWatts => maxSpptWatts ?? maxWatts;
  int get effectiveMinFpptWatts => minFpptWatts ?? minWatts;
  int get effectiveMaxFpptWatts => maxFpptWatts ?? maxWatts;

  bool get isSupported => supportsSppt || supportsFppt || supportsThermalLimit;

  @override
  bool operator ==(Object other) =>
      other is ApuPowerCapabilities &&
      other.supportsSppt == supportsSppt &&
      other.supportsFppt == supportsFppt &&
      other.supportsThermalLimit == supportsThermalLimit &&
      other.minWatts == minWatts &&
      other.maxWatts == maxWatts &&
      other.minSplWatts == minSplWatts &&
      other.maxSplWatts == maxSplWatts &&
      other.minSpptWatts == minSpptWatts &&
      other.maxSpptWatts == maxSpptWatts &&
      other.minFpptWatts == minFpptWatts &&
      other.maxFpptWatts == maxFpptWatts &&
      other.minTempC == minTempC &&
      other.maxTempC == maxTempC;

  @override
  int get hashCode => Object.hash(
    supportsSppt,
    supportsFppt,
    supportsThermalLimit,
    minWatts,
    maxWatts,
    minSplWatts,
    maxSplWatts,
    minSpptWatts,
    maxSpptWatts,
    minFpptWatts,
    maxFpptWatts,
    minTempC,
    maxTempC,
  );

  @override
  String toString() =>
      'ApuPowerCapabilities(supportsSppt: $supportsSppt, '
      'supportsFppt: $supportsFppt, '
      'supportsThermalLimit: $supportsThermalLimit, '
      'minWatts: $minWatts, maxWatts: $maxWatts, '
      'minSplWatts: $minSplWatts, maxSplWatts: $maxSplWatts, '
      'minSpptWatts: $minSpptWatts, maxSpptWatts: $maxSpptWatts, '
      'minFpptWatts: $minFpptWatts, maxFpptWatts: $maxFpptWatts, '
      'minTempC: $minTempC, maxTempC: $maxTempC)';
}

/// Current APU power limits (in Watts) and thermal limit (in °C).
@immutable
class ApuPowerLimits {
  const ApuPowerLimits({
    this.splWatts,
    this.spptWatts,
    this.fpptWatts,
    this.thermalLimitC,
  });

  final int? splWatts;
  final int? spptWatts;
  final int? fpptWatts;
  final int? thermalLimitC;

  @override
  bool operator ==(Object other) =>
      other is ApuPowerLimits &&
      other.splWatts == splWatts &&
      other.spptWatts == spptWatts &&
      other.fpptWatts == fpptWatts &&
      other.thermalLimitC == thermalLimitC;

  @override
  int get hashCode =>
      Object.hash(splWatts, spptWatts, fpptWatts, thermalLimitC);

  @override
  String toString() =>
      'ApuPowerLimits(splWatts: $splWatts, spptWatts: $spptWatts, '
      'fpptWatts: $fpptWatts, thermalLimitC: $thermalLimitC)';
}

/// Controls APU sustained/slow/fast power limits and thermal ceiling.
abstract interface class ApuPowerPort {
  /// Reports which limits the host supports and their safe ranges.
  Future<ApuPowerCapabilities> capabilities();

  /// Reads the current power and thermal limits, or null if unreadable.
  /// Throws [ApuPowerException] on read failure.
  Future<ApuPowerLimits?> read();

  /// Applies any non-null power or thermal limits, enforcing
  /// `splWatts <= spptWatts <= fpptWatts` and safe hardware bounds.
  /// Throws [ApuPowerException] on write failure.
  Future<void> apply({
    int? splWatts,
    int? spptWatts,
    int? fpptWatts,
    int? thermalLimitC,
  });

  Future<void> dispose();
}

/// Inert backend for platforms or machines without APU power limit support.
class UnsupportedApuPower implements ApuPowerPort {
  const UnsupportedApuPower();

  @override
  Future<ApuPowerCapabilities> capabilities() async =>
      ApuPowerCapabilities.unsupported;

  @override
  Future<ApuPowerLimits?> read() async => null;

  @override
  Future<void> apply({
    int? splWatts,
    int? spptWatts,
    int? fpptWatts,
    int? thermalLimitC,
  }) async {}

  @override
  Future<void> dispose() async {}
}
