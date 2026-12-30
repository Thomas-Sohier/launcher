// Linux system telemetry reader using `/proc/stat`, `/proc/meminfo`,
// `/sys/class/drm/card*/device`, and `/sys/class/hwmon/hwmon*`.
// All filesystem access is injectable so parsers and readers are unit-testable
// from any platform.

import 'dart:io';

import 'package:launcher_hardware/src/cpu_topology_service.dart'
    show parseCpuList;
import 'package:launcher_hardware/src/system_monitor_port.dart';
import 'package:launcher_hardware/src/system_telemetry.dart';
import 'package:path/path.dart' as p;

typedef ProcFileReader = Future<String?> Function(String path);
typedef SysDirLister = Future<List<String>> Function(String path);

/// Cumulative jiffies from a single `/proc/stat` line.
typedef CpuSample = ({int active, int total});

/// Parsed `/proc/stat` snapshot, keyed by logical CPU index.
typedef ProcStatSnapshot = ({CpuSample? aggregate, Map<int, CpuSample> cores});

/// Parses `/proc/stat` into aggregate and per-core CPU counters.
ProcStatSnapshot parseProcStat(String raw) {
  CpuSample? aggregate;
  final cores = <int, CpuSample>{};

  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('cpu')) continue;
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length < 5) continue;
    final key = parts[0];
    final values = <int>[
      for (var i = 1; i < parts.length; i++) ?int.tryParse(parts[i]),
    ];
    if (values.length < 4) continue;
    final total = values.fold<int>(0, (sum, v) => sum + v);
    final idle = values[3] + (values.length > 4 ? values[4] : 0);
    final sample = (active: total - idle, total: total);
    if (key == 'cpu') {
      aggregate = sample;
    } else {
      final index = int.tryParse(key.substring(3));
      if (index != null) cores[index] = sample;
    }
  }
  return (aggregate: aggregate, cores: cores);
}

/// Computes integer utilization percentage (0..100) between two samples.
int? computeCpuUsage(CpuSample previous, CpuSample current) {
  final totalDelta = current.total - previous.total;
  final activeDelta = current.active - previous.active;
  if (totalDelta <= 0 || activeDelta < 0) return null;
  return (activeDelta * 100 / totalDelta).round().clamp(0, 100);
}

/// Parses `/proc/meminfo` into used and total memory in bytes.
({int usedBytes, int totalBytes})? parseProcMeminfo(String raw) {
  int? totalKb;
  int? availableKb;
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('MemTotal:')) {
      totalKb = _parseFirstInt(trimmed.substring('MemTotal:'.length));
    } else if (trimmed.startsWith('MemAvailable:')) {
      availableKb = _parseFirstInt(trimmed.substring('MemAvailable:'.length));
    }
  }
  if (totalKb == null || totalKb <= 0 || availableKb == null) return null;
  final usedKb = (totalKb - availableKb).clamp(0, totalKb);
  return (usedBytes: usedKb * 1024, totalBytes: totalKb * 1024);
}

/// Parses amdgpu `pp_dpm_sclk` to extract the currently active clock in MHz.
/// Example line: `1: 1100Mhz *`
int? parseAmdgpuSclk(String raw) {
  for (final line in raw.split('\n')) {
    if (!line.contains('*')) continue;
    final match = RegExp(r'(\d+)\s*mhz', caseSensitive: false).firstMatch(line);
    if (match != null) return int.tryParse(match.group(1)!);
  }
  return null;
}

int? _parseFirstInt(String raw) {
  final match = RegExp(r'-?\d+').firstMatch(raw);
  return match == null ? null : int.tryParse(match.group(0)!);
}

Future<String?> _defaultReadFile(String path) async {
  try {
    return await File(path).readAsString();
  } on FileSystemException {
    return null;
  }
}

Future<List<String>> _defaultListDirs(String path) async {
  try {
    final dir = Directory(path);
    if (!await dir.exists()) return const [];
    final entries = <String>[];
    await for (final entity in dir.list(followLinks: false)) {
      entries.add(entity.path);
    }
    entries.sort();
    return entries;
  } on FileSystemException {
    return const [];
  }
}

class LinuxSystemMonitor implements SystemMonitorPort {
  LinuxSystemMonitor({
    this.procRoot = '/proc',
    this.sysClassRoot = '/sys/class',
    this.sysDevicesRoot = '/sys/devices',
    ProcFileReader? readFile,
    SysDirLister? listDirs,
  }) : _readFile = readFile ?? _defaultReadFile,
       _listDirs = listDirs ?? _defaultListDirs;

  final String procRoot;
  final String sysClassRoot;
  final String sysDevicesRoot;
  final ProcFileReader _readFile;
  final SysDirLister _listDirs;

  ProcStatSnapshot? _previousStat;

  @override
  void reset() {
    _previousStat = null;
  }

  @override
  Future<SystemTelemetry?> read() async {
    final statRaw = await _readFile(p.join(procRoot, 'stat'));
    final presentRaw = await _readFile(
      p.join(sysDevicesRoot, 'system', 'cpu', 'present'),
    );
    final meminfoRaw = await _readFile(p.join(procRoot, 'meminfo'));
    final gpu = await _readDrm();
    final hwmon = await _readHwmon();

    int? cpuPercent;
    var corePercents = const <int?>[];
    if (statRaw != null) {
      final current = parseProcStat(statRaw);
      final previous = _previousStat;
      _previousStat = current;
      if (previous != null) {
        if (previous.aggregate != null && current.aggregate != null) {
          cpuPercent = computeCpuUsage(previous.aggregate!, current.aggregate!);
        }
        final present = presentRaw == null
            ? const <int>[]
            : parseCpuList(presentRaw);
        final indices = present.isNotEmpty
            ? present
            : (current.cores.keys.toList()..sort());
        if (indices.isNotEmpty) {
          corePercents = [
            for (final index in indices)
              if (current.cores[index] case final cur?)
                switch (previous.cores[index]) {
                  final prev? => computeCpuUsage(prev, cur) ?? 0,
                  null => 0,
                }
              else
                null,
          ];
        }
      }
    }

    final mem = meminfoRaw == null ? null : parseProcMeminfo(meminfoRaw);
    final telemetry = SystemTelemetry(
      cpuPercent: cpuPercent,
      corePercents: corePercents,
      gpuPercent: gpu.busyPercent,
      gpuClockMhz: gpu.clockMhz,
      ramUsedBytes: mem?.usedBytes,
      ramTotalBytes: mem?.totalBytes,
      vramUsedBytes: gpu.vramUsedBytes,
      vramTotalBytes: gpu.vramTotalBytes,
      gttUsedBytes: gpu.gttUsedBytes,
      gttTotalBytes: gpu.gttTotalBytes,
      cpuTempC: hwmon.cpuTempC,
      gpuTempC: hwmon.gpuTempC,
      apuPowerWatts: hwmon.powerWatts,
      fanRpm: hwmon.fanRpm,
    );
    return telemetry.hasAnyData ? telemetry : null;
  }

  Future<
    ({
      int? busyPercent,
      int? clockMhz,
      int? vramUsedBytes,
      int? vramTotalBytes,
      int? gttUsedBytes,
      int? gttTotalBytes,
    })
  >
  _readDrm() async {
    final cards = await _listDirs(p.join(sysClassRoot, 'drm'));
    for (final cardPath in cards) {
      final base = p.basename(cardPath);
      if (!RegExp(r'^card\d+$').hasMatch(base)) continue;
      final deviceDir = p.join(cardPath, 'device');
      final busyRaw = await _readFile(p.join(deviceDir, 'gpu_busy_percent'));
      final vramUsedRaw = await _readFile(
        p.join(deviceDir, 'mem_info_vram_used'),
      );
      final vramTotalRaw = await _readFile(
        p.join(deviceDir, 'mem_info_vram_total'),
      );
      final gttUsedRaw = await _readFile(
        p.join(deviceDir, 'mem_info_gtt_used'),
      );
      final gttTotalRaw = await _readFile(
        p.join(deviceDir, 'mem_info_gtt_total'),
      );
      final sclkRaw = await _readFile(p.join(deviceDir, 'pp_dpm_sclk'));
      final busy = busyRaw == null ? null : int.tryParse(busyRaw.trim());
      final vramUsed = vramUsedRaw == null
          ? null
          : int.tryParse(vramUsedRaw.trim());
      final vramTotal = vramTotalRaw == null
          ? null
          : int.tryParse(vramTotalRaw.trim());
      final gttUsed = gttUsedRaw == null
          ? null
          : int.tryParse(gttUsedRaw.trim());
      final gttTotal = gttTotalRaw == null
          ? null
          : int.tryParse(gttTotalRaw.trim());
      final clock = sclkRaw == null ? null : parseAmdgpuSclk(sclkRaw);
      if (busy != null ||
          vramUsed != null ||
          gttUsed != null ||
          clock != null) {
        return (
          busyPercent: busy?.clamp(0, 100),
          clockMhz: clock,
          vramUsedBytes: vramUsed,
          vramTotalBytes: vramTotal,
          gttUsedBytes: gttUsed,
          gttTotalBytes: gttTotal,
        );
      }
    }
    return (
      busyPercent: null,
      clockMhz: null,
      vramUsedBytes: null,
      vramTotalBytes: null,
      gttUsedBytes: null,
      gttTotalBytes: null,
    );
  }

  Future<({int? cpuTempC, int? gpuTempC, double? powerWatts, int? fanRpm})>
  _readHwmon() async {
    int? cpuTempC;
    int? gpuTempC;
    double? powerWatts;
    int? fanRpm;
    final amdgpuDirs = <String>[];

    final dirs = await _listDirs(p.join(sysClassRoot, 'hwmon'));
    for (final dir in dirs) {
      final name = (await _readFile(p.join(dir, 'name')))?.trim().toLowerCase();
      if (name == null || name.isEmpty) continue;

      if (cpuTempC == null &&
          (name == 'k10temp' || name == 'coretemp' || name == 'zenpower')) {
        final raw = await _readFile(p.join(dir, 'temp1_input'));
        final milli = raw == null ? null : int.tryParse(raw.trim());
        if (milli != null && milli > 0) cpuTempC = (milli / 1000).round();
      }

      if (name == 'amdgpu') {
        amdgpuDirs.add(dir);
      }

      if (fanRpm == null || fanRpm == 0) {
        final sampled = await _readHwmonFanRpm(dir);
        if (sampled != null && (fanRpm == null || sampled > 0)) {
          fanRpm = sampled;
        }
      }
    }

    // When an external AMD GPU is attached alongside an APU, prefer the
    // integrated GPU whose hwmon exposes the APU-only `vddnb` rail.
    String? selectedAmdgpu;
    if (amdgpuDirs.length == 1) {
      selectedAmdgpu = amdgpuDirs.first;
    } else if (amdgpuDirs.length > 1) {
      for (final dir in amdgpuDirs) {
        final label = (await _readFile(
          p.join(dir, 'in1_label'),
        ))?.trim().toLowerCase();
        if (label == 'vddnb') {
          selectedAmdgpu = dir;
          break;
        }
      }
      selectedAmdgpu ??= amdgpuDirs.first;
    }

    if (selectedAmdgpu != null) {
      final rawTemp = await _readFile(p.join(selectedAmdgpu, 'temp1_input'));
      final milli = rawTemp == null ? null : int.tryParse(rawTemp.trim());
      if (milli != null && milli > 0) gpuTempC = (milli / 1000).round();

      final rawPower =
          await _readFile(p.join(selectedAmdgpu, 'power1_average')) ??
          await _readFile(p.join(selectedAmdgpu, 'power1_input'));
      final micro = rawPower == null ? null : int.tryParse(rawPower.trim());
      if (micro != null && micro >= 0) powerWatts = micro / 1000000.0;
    }

    return (
      cpuTempC: cpuTempC,
      gpuTempC: gpuTempC,
      powerWatts: powerWatts,
      fanRpm: fanRpm,
    );
  }

  /// Reads the first active fan channel (`fan1_input`..`fan4_input`) in a
  /// single hwmon directory, preferring a positive RPM over a zero reading
  /// (e.g. an unused secondary fan header).
  Future<int?> _readHwmonFanRpm(String hwmonDir) async {
    int? zeroFallback;
    for (var i = 1; i <= 4; i++) {
      final raw = await _readFile(p.join(hwmonDir, 'fan${i}_input'));
      final rpm = raw == null ? null : int.tryParse(raw.trim());
      if (rpm == null || rpm < 0) continue;
      if (rpm > 0) return rpm;
      zeroFallback ??= 0;
    }
    return zeroFallback;
  }
}
