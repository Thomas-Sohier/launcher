// Contract for GPU clock range control (minimum / maximum MHz).
//
// Nothing above this layer knows about DRM card paths or `pp_od_clk_voltage`.

import 'package:meta/meta.dart';

/// Failure when reading or applying the GPU clock range.
class GpuClockRangeException implements Exception {
  const GpuClockRangeException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Hardware GPU clock bounds and current min/max configuration, in MHz.
@immutable
class GpuClockBounds {
  const GpuClockBounds({
    required this.minMhz,
    required this.maxMhz,
    this.currentMinMhz,
    this.currentMaxMhz,
    this.manual = false,
  });

  final int minMhz;
  final int maxMhz;
  final int? currentMinMhz;
  final int? currentMaxMhz;
  final bool manual;

  @override
  bool operator ==(Object other) =>
      other is GpuClockBounds &&
      other.minMhz == minMhz &&
      other.maxMhz == maxMhz &&
      other.currentMinMhz == currentMinMhz &&
      other.currentMaxMhz == currentMaxMhz &&
      other.manual == manual;

  @override
  int get hashCode =>
      Object.hash(minMhz, maxMhz, currentMinMhz, currentMaxMhz, manual);

  @override
  String toString() =>
      'GpuClockBounds(minMhz: $minMhz, maxMhz: $maxMhz, '
      'currentMinMhz: $currentMinMhz, currentMaxMhz: $currentMaxMhz, '
      'manual: $manual)';
}

/// Controls the GPU clock range (automatic or manual min/max MHz).
abstract interface class GpuClockRangePort {
  /// False when the host exposes no writable GPU clock range interface.
  Future<bool> isAvailable();

  /// Reads hardware clock bounds and current settings, or null if unavailable.
  /// Throws [GpuClockRangeException] on read failure.
  Future<GpuClockBounds?> read();

  /// Sets the GPU clock range in MHz.
  /// Passing both `minMhz: null` and `maxMhz: null` restores automatic mode.
  /// Passing one or both switches to manual mode and commits the range.
  /// Throws [GpuClockRangeException] on validation or write failure.
  Future<void> setRange({int? minMhz, int? maxMhz});

  Future<void> dispose();
}

/// Inert backend for platforms or machines without GPU clock range support.
class UnsupportedGpuClockRange implements GpuClockRangePort {
  const UnsupportedGpuClockRange();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<GpuClockBounds?> read() async => null;

  @override
  Future<void> setRange({int? minMhz, int? maxMhz}) async {}

  @override
  Future<void> dispose() async {}
}
