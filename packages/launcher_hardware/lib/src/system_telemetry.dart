// System telemetry snapshot shown in the Quick Menu Performance tab.

import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:meta/meta.dart';

/// Resolved RAM and VRAM readings for display, accounting for unified APU
/// memory (GTT shared with system RAM) and any configured software VRAM cap.
@immutable
class ResolvedMemory {
  const ResolvedMemory({
    this.ramUsedBytes,
    this.ramTotalBytes,
    this.vramUsedBytes,
    this.vramTotalBytes,
    this.isUnified = false,
  });

  final int? ramUsedBytes;
  final int? ramTotalBytes;
  final int? vramUsedBytes;
  final int? vramTotalBytes;

  /// True when GPU memory is dynamically shared from system RAM (APU GTT).
  final bool isUnified;

  bool get hasRam =>
      ramUsedBytes != null && ramTotalBytes != null && ramTotalBytes! > 0;

  bool get hasVram =>
      vramUsedBytes != null && vramTotalBytes != null && vramTotalBytes! > 0;

  @override
  bool operator ==(Object other) =>
      other is ResolvedMemory &&
      other.ramUsedBytes == ramUsedBytes &&
      other.ramTotalBytes == ramTotalBytes &&
      other.vramUsedBytes == vramUsedBytes &&
      other.vramTotalBytes == vramTotalBytes &&
      other.isUnified == isUnified;

  @override
  int get hashCode => Object.hash(
    ramUsedBytes,
    ramTotalBytes,
    vramUsedBytes,
    vramTotalBytes,
    isUnified,
  );
}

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
  static const int _bytesPerMiB = 1024 * 1024;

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

  /// Single entry point computing coherent RAM and VRAM readings from raw
  /// kernel counters, accounting for unified APU memory (GTT backed by system
  /// RAM) and any active software [vramLimitMb] cap (`DXVK_CONFIG` / Mesa).
  ///
  /// On a unified APU in BIOS Auto mode ([usesDynamicGpuMemory]):
  /// - Usable physical pool = `ramTotalBytes + vramTotalBytes`.
  /// - VRAM budget = `min(vramLimitMb, vramTotal + gttTotal)` when a cap is
  ///   active, otherwise `vramTotal + gttTotal`.
  /// - RAM budget = `pool - vramBudget`, so `RAM + VRAM` stays equal to the
  ///   machine's usable pool.
  /// - `gttUsedBytes` is subtracted from `ramUsedBytes` so GPU allocations in
  ///   system RAM are not counted twice.
  ResolvedMemory resolveMemory({int? vramLimitMb}) {
    final limitBytes = (vramLimitMb != null && vramLimitMb > 0)
        ? vramLimitMb * _bytesPerMiB
        : null;

    if (!usesDynamicGpuMemory) {
      final resolvedVramTotal = switch ((vramTotalBytes, limitBytes)) {
        (final total?, final cap?) when total > 0 => cap < total ? cap : total,
        (final total?, _) => total,
        _ => null,
      };
      return ResolvedMemory(
        ramUsedBytes: ramUsedBytes,
        ramTotalBytes: ramTotalBytes,
        vramUsedBytes: vramUsedBytes,
        vramTotalBytes: resolvedVramTotal,
      );
    }

    final hwVramMax = vramTotalBytes! + gttTotalBytes!;
    final vramBudget = limitBytes != null && limitBytes < hwVramMax
        ? limitBytes
        : hwVramMax;
    final gttUsed = gttUsedBytes ?? 0;
    final resolvedRamUsed = ramUsedBytes == null
        ? null
        : (ramUsedBytes! - gttUsed).clamp(0, ramUsedBytes!);
    final totalPool = ramTotalBytes == null
        ? null
        : ramTotalBytes! + vramTotalBytes!;
    final resolvedRamTotal = totalPool == null
        ? null
        : (totalPool - vramBudget).clamp(0, totalPool);

    return ResolvedMemory(
      ramUsedBytes: resolvedRamUsed,
      ramTotalBytes: resolvedRamTotal,
      vramUsedBytes: effectiveVramUsedBytes,
      vramTotalBytes: vramBudget,
      isUnified: true,
    );
  }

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
