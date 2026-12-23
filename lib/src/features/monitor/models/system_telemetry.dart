// System telemetry snapshot shown in the Quick Menu Performance tab.

import 'package:flutter/foundation.dart';

@immutable
class SystemTelemetry {
  SystemTelemetry({
    this.cpuPercent,
    List<int> corePercents = const [],
    this.gpuPercent,
    this.gpuClockMhz,
    this.ramUsedBytes,
    this.ramTotalBytes,
    this.vramUsedBytes,
    this.vramTotalBytes,
    this.cpuTempC,
    this.gpuTempC,
    this.apuPowerWatts,
    this.fanRpm,
  }) : corePercents = List.unmodifiable(corePercents);

  const SystemTelemetry.empty()
    : cpuPercent = null,
      corePercents = const [],
      gpuPercent = null,
      gpuClockMhz = null,
      ramUsedBytes = null,
      ramTotalBytes = null,
      vramUsedBytes = null,
      vramTotalBytes = null,
      cpuTempC = null,
      gpuTempC = null,
      apuPowerWatts = null,
      fanRpm = null;

  /// Aggregate CPU utilization (0..100).
  final int? cpuPercent;

  /// Per-logical-core CPU utilization (0..100 each).
  final List<int> corePercents;

  /// GPU busy percentage (0..100).
  final int? gpuPercent;

  /// Active GPU clock frequency in MHz.
  final int? gpuClockMhz;

  final int? ramUsedBytes;
  final int? ramTotalBytes;
  final int? vramUsedBytes;
  final int? vramTotalBytes;

  final int? cpuTempC;
  final int? gpuTempC;
  final double? apuPowerWatts;
  final int? fanRpm;

  bool get hasAnyData =>
      cpuPercent != null ||
      corePercents.isNotEmpty ||
      gpuPercent != null ||
      gpuClockMhz != null ||
      (ramUsedBytes != null && ramTotalBytes != null) ||
      (vramUsedBytes != null && vramTotalBytes != null) ||
      cpuTempC != null ||
      gpuTempC != null ||
      apuPowerWatts != null ||
      fanRpm != null;

  @override
  bool operator ==(Object other) =>
      other is SystemTelemetry &&
      other.cpuPercent == cpuPercent &&
      listEquals(other.corePercents, corePercents) &&
      other.gpuPercent == gpuPercent &&
      other.gpuClockMhz == gpuClockMhz &&
      other.ramUsedBytes == ramUsedBytes &&
      other.ramTotalBytes == ramTotalBytes &&
      other.vramUsedBytes == vramUsedBytes &&
      other.vramTotalBytes == vramTotalBytes &&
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
    cpuTempC,
    gpuTempC,
    apuPowerWatts,
    fanRpm,
  );
}
