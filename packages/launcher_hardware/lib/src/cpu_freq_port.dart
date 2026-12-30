// Contract for CPU maximum frequency capping (`cpufreq/scaling_max_freq`).
//
// Nothing above this layer knows about sysfs paths or CPU policy directories.

import 'package:meta/meta.dart';

/// Failure when reading or writing the CPU maximum frequency.
class CpuFreqException implements Exception {
  const CpuFreqException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Hardware frequency bounds and current maximum frequency cap, in MHz.
@immutable
class CpuFreqRange {
  const CpuFreqRange({
    required this.minMhz,
    required this.maxMhz,
    required this.currentMaxMhz,
  });

  final int minMhz;
  final int maxMhz;
  final int currentMaxMhz;

  /// True when the active cap is below the hardware maximum frequency.
  bool get isCapped => currentMaxMhz < maxMhz;

  @override
  bool operator ==(Object other) =>
      other is CpuFreqRange &&
      other.minMhz == minMhz &&
      other.maxMhz == maxMhz &&
      other.currentMaxMhz == currentMaxMhz;

  @override
  int get hashCode => Object.hash(minMhz, maxMhz, currentMaxMhz);

  @override
  String toString() =>
      'CpuFreqRange(minMhz: $minMhz, maxMhz: $maxMhz, '
      'currentMaxMhz: $currentMaxMhz)';
}

/// Controls the maximum CPU frequency across online cores.
abstract interface class CpuFreqPort {
  /// False when the host exposes no writable CPU frequency cap.
  Future<bool> isAvailable();

  /// Reads the hardware bounds and current cap in MHz, or null if unavailable.
  /// Throws [CpuFreqException] on read failure.
  Future<CpuFreqRange?> read();

  /// Sets the maximum frequency cap in MHz across online policies.
  /// Passing `null` restores the hardware maximum (Auto / uncapped).
  /// Throws [CpuFreqException] on write or readback failure.
  Future<void> setMaxFreqMhz(int? mhz);

  Future<void> dispose();
}

/// Inert backend for platforms or machines without CPU frequency cap support.
class UnsupportedCpuFreq implements CpuFreqPort {
  const UnsupportedCpuFreq();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<CpuFreqRange?> read() async => null;

  @override
  Future<void> setMaxFreqMhz(int? mhz) async {}

  @override
  Future<void> dispose() async {}
}
