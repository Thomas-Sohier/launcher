// System telemetry snapshot shown in the Quick Menu Performance tab.

import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:meta/meta.dart';

@immutable
class SystemTelemetry {
  SystemTelemetry({
    this.cpuPercent,
    List<int?> corePercents = const [],
    this.gpuPercent,
    this.gpuClockMhz,
    this.ramUsedBytes,
    this.ramTotalBytes,
    this.vramUsedBytes,
    this.vramTotalBytes,
    this.gttUsedBytes,
    this.gttTotalBytes,
    this.cpuTempC,
    this.gpuTempC,
    this.apuPowerWatts,
    this.fanRpm,
  }) : corePercents = List.unmodifiable(corePercents);

  static const int _dynamicUmaThresholdBytes = 1024 * 1024 * 1024;

  /// Aggregate CPU utilization (0..100).
  final int? cpuPercent;

  /// Per-logical-core CPU utilization (0..100 each), or `null` for an offline
  /// core.
  final List<int?> corePercents;

  /// Number of online logical cores represented in [corePercents].
  int get onlineCoreCount => corePercents.where((c) => c != null).length;

  /// Total number of logical cores represented in [corePercents] (online +
  /// offline).
  int get totalCoreCount => corePercents.length;

  /// GPU busy percentage (0..100).
  final int? gpuPercent;

  /// Active GPU clock frequency in MHz.
  final int? gpuClockMhz;

  final int? ramUsedBytes;
  final int? ramTotalBytes;
  final int? vramUsedBytes;
  final int? vramTotalBytes;
  final int? gttUsedBytes;
  final int? gttTotalBytes;

  final int? cpuTempC;
  final int? gpuTempC;
  final double? apuPowerWatts;
  final int? fanRpm;

  /// Whether GPU memory is dynamically shared via GTT (e.g. an AMD APU with
  /// BIOS UMA set to "Auto", exposing a small <= 1 GiB static VRAM carveout
  /// backed by a larger GTT pool).
  bool get usesDynamicGpuMemory {
    final vramTotal = vramTotalBytes;
    final gttTotal = gttTotalBytes;
    return vramTotal != null &&
        gttTotal != null &&
        gttTotal > 0 &&
        vramTotal <= _dynamicUmaThresholdBytes &&
        gttTotal > vramTotal;
  }

  /// Effective GPU memory used in bytes, combining VRAM and GTT when
  /// [usesDynamicGpuMemory] is true.
  int? get effectiveVramUsedBytes {
    if (!usesDynamicGpuMemory) return vramUsedBytes;
    if (vramUsedBytes == null && gttUsedBytes == null) return null;
    return (vramUsedBytes ?? 0) + (gttUsedBytes ?? 0);
  }

  /// Effective GPU memory total in bytes, combining VRAM and GTT when
  /// [usesDynamicGpuMemory] is true.
  int? get effectiveVramTotalBytes =>
      usesDynamicGpuMemory ? vramTotalBytes! + gttTotalBytes! : vramTotalBytes;

  bool get hasAnyData =>
      cpuPercent != null ||
      corePercents.isNotEmpty ||
      gpuPercent != null ||
      gpuClockMhz != null ||
      (ramUsedBytes != null && ramTotalBytes != null) ||
      (vramUsedBytes != null && vramTotalBytes != null) ||
      (gttUsedBytes != null && gttTotalBytes != null) ||
      cpuTempC != null ||
      gpuTempC != null ||
      apuPowerWatts != null ||
      fanRpm != null;

  @override
  bool operator ==(Object other) =>
      other is SystemTelemetry &&
      other.cpuPercent == cpuPercent &&
      valueListEquals(other.corePercents, corePercents) &&
      other.gpuPercent == gpuPercent &&
      other.gpuClockMhz == gpuClockMhz &&
      other.ramUsedBytes == ramUsedBytes &&
      other.ramTotalBytes == ramTotalBytes &&
      other.vramUsedBytes == vramUsedBytes &&
      other.vramTotalBytes == vramTotalBytes &&
      other.gttUsedBytes == gttUsedBytes &&
      other.gttTotalBytes == gttTotalBytes &&
      other.cpuTempC == cpuTempC &&
      other.gpuTempC == gpuTempC &&
      other.apuPowerWatts == apuPowerWatts &&
      other.fanRpm == fanRpm;

  @override
  int get hashCode => Object.hash(
    cpuPercent,
    Object.hashAll(corePercents),
    gpuPercent,
    gpuClockMhz,
    ramUsedBytes,
    ramTotalBytes,
    vramUsedBytes,
    vramTotalBytes,
    gttUsedBytes,
    gttTotalBytes,
    cpuTempC,
    gpuTempC,
    apuPowerWatts,
    fanRpm,
  );
}
