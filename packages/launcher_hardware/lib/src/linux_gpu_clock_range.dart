// Linux sysfs backend for AMD GPU clock range (`power_dpm_force_performance_level`
// and `pp_od_clk_voltage`).
//
// Discovers an AMD DRM card under `/sys/class/drm/card*/device/` exposing
// writable `power_dpm_force_performance_level` and `pp_od_clk_voltage`.
// Write access is granted to the `wheel` group via
// `deploy/udev/99-switch-launcher-legion-go.rules`.
//
// All operations go through [SysfsFs] (zero `*Sync` calls).

import 'dart:io';

import 'package:launcher_hardware/src/gpu_clock_range_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;

final _cardDirPattern = RegExp(r'^card(\d+)$');
final _odSclkEntryPattern = RegExp(
  r'^\s*([01]):\s*(\d+)\s*mhz\b',
  caseSensitive: false,
);
final _odRangeSclkPattern = RegExp(
  r'^\s*SCLK:\s*(\d+)\s*mhz\s+(\d+)\s*mhz\b',
  caseSensitive: false,
);

int _cardIndex(String path) {
  final match = _cardDirPattern.firstMatch(p.basename(path));
  return match == null ? 0 : (int.tryParse(match.group(1)!) ?? 0);
}

class _GpuCardPaths {
  const _GpuCardPaths({required this.perfLevelPath, required this.odPath});

  final String perfLevelPath;
  final String odPath;
}

class LinuxGpuClockRange implements GpuClockRangePort {
  LinuxGpuClockRange({
    this.drmBasePath = defaultDrmBasePath,
    SysfsFs fs = const LinuxSysfsFs(),
  }) : _fs = fs;

  static const defaultDrmBasePath = '/sys/class/drm';

  final String drmBasePath;
  final SysfsFs _fs;

  Future<_GpuCardPaths?> _findCard() async {
    final entries = await _fs.listDirs(drmBasePath);
    final cards = <String>[
      for (final entry in entries)
        if (_cardDirPattern.hasMatch(p.basename(entry))) entry,
    ];
    cards.sort((a, b) {
      final cmp = _cardIndex(a).compareTo(_cardIndex(b));
      return cmp != 0 ? cmp : a.compareTo(b);
    });

    for (final card in cards) {
      final deviceDir = p.join(card, 'device');
      final perfLevelPath = p.join(
        deviceDir,
        'power_dpm_force_performance_level',
      );
      final odPath = p.join(deviceDir, 'pp_od_clk_voltage');
      if (await _fs.exists(perfLevelPath) &&
          await _fs.isWritable(perfLevelPath) &&
          await _fs.exists(odPath) &&
          await _fs.isWritable(odPath)) {
        try {
          final odRaw = await _fs.read(odPath);
          if (odRaw != null &&
              parseOdClkVoltage(odRaw, manual: false) != null) {
            return _GpuCardPaths(perfLevelPath: perfLevelPath, odPath: odPath);
          }
        } on Object {
          // Unreadable pp_od_clk_voltage: skip this card.
        }
      }
    }
    return null;
  }

  /// Parses `pp_od_clk_voltage` content along with the DPM performance level.
  static GpuClockBounds? parseOdClkVoltage(String raw, {required bool manual}) {
    String? section;
    int? minMhz;
    int? maxMhz;
    int? currentMinMhz;
    int? currentMaxMhz;

    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('OD_') && trimmed.endsWith(':')) {
        section = trimmed;
        continue;
      }
      if (section == 'OD_SCLK:') {
        final match = _odSclkEntryPattern.firstMatch(trimmed);
        if (match != null) {
          final index = match.group(1);
          final value = int.tryParse(match.group(2)!);
          if (value != null && value > 0) {
            if (index == '0') currentMinMhz = value;
            if (index == '1') currentMaxMhz = value;
          }
        }
      } else if (section == 'OD_RANGE:') {
        final match = _odRangeSclkPattern.firstMatch(trimmed);
        if (match != null) {
          final lo = int.tryParse(match.group(1)!);
          final hi = int.tryParse(match.group(2)!);
          if (lo != null && hi != null && lo > 0 && hi >= lo) {
            minMhz = lo;
            maxMhz = hi;
          }
        }
      }
    }

    if (minMhz == null || maxMhz == null) return null;
    return GpuClockBounds(
      minMhz: minMhz,
      maxMhz: maxMhz,
      currentMinMhz: currentMinMhz,
      currentMaxMhz: currentMaxMhz,
      manual: manual,
    );
  }

  @override
  Future<bool> isAvailable() async => await _findCard() != null;

  @override
  Future<GpuClockBounds?> read() async {
    final card = await _findCard();
    if (card == null) return null;
    try {
      final odRaw = await _fs.read(card.odPath);
      if (odRaw == null || odRaw.trim().isEmpty) return null;
      final levelRaw = await _fs.read(card.perfLevelPath);
      final manual = levelRaw?.trim() == 'manual';
      return parseOdClkVoltage(odRaw, manual: manual);
    } on FileSystemException catch (e) {
      throw GpuClockRangeException(
        'Could not read GPU clock range: ${e.message}',
      );
    } on Object catch (e) {
      throw GpuClockRangeException('Could not read GPU clock range: $e');
    }
  }

  @override
  Future<void> setRange({int? minMhz, int? maxMhz}) async {
    if (minMhz != null && maxMhz != null && minMhz > maxMhz) {
      throw GpuClockRangeException(
        'Minimum GPU clock ($minMhz MHz) must not exceed maximum ($maxMhz MHz)',
      );
    }

    final card = await _findCard();
    if (card == null) {
      throw const GpuClockRangeException(
        'GPU clock range control is not available',
      );
    }

    if (minMhz == null && maxMhz == null) {
      try {
        await _fs.write(card.odPath, 'r');
        await _fs.write(card.odPath, 'c');
        await _fs.write(card.perfLevelPath, 'auto');
      } on FileSystemException catch (e) {
        throw GpuClockRangeException(
          'Could not reset GPU clock range to auto: ${e.message}',
        );
      } on Object catch (e) {
        throw GpuClockRangeException(
          'Could not reset GPU clock range to auto: $e',
        );
      }
      return;
    }

    final bounds = await read();
    if (bounds == null) {
      throw const GpuClockRangeException(
        'Could not read GPU hardware clock bounds',
      );
    }

    final targetMin = (minMhz ?? bounds.minMhz).clamp(
      bounds.minMhz,
      bounds.maxMhz,
    );
    final targetMax = (maxMhz ?? bounds.maxMhz).clamp(
      bounds.minMhz,
      bounds.maxMhz,
    );
    if (targetMin > targetMax) {
      throw GpuClockRangeException(
        'Clamped minimum GPU clock ($targetMin MHz) exceeds maximum '
        '($targetMax MHz)',
      );
    }

    final previousLevel = (await _fs.read(card.perfLevelPath))?.trim();
    try {
      await _fs.write(card.perfLevelPath, 'manual');
      await _fs.write(card.odPath, 's 0 $targetMin');
      await _fs.write(card.odPath, 's 1 $targetMax');
      await _fs.write(card.odPath, 'c');
    } on Object catch (e) {
      await _rollback(card, previousLevel);
      if (e is GpuClockRangeException) rethrow;
      if (e is FileSystemException) {
        throw GpuClockRangeException(
          'Could not set GPU clock range: ${e.message}',
        );
      }
      throw GpuClockRangeException('Could not set GPU clock range: $e');
    }
  }

  Future<void> _rollback(_GpuCardPaths card, String? previousLevel) async {
    try {
      await _fs.write(card.odPath, 'r');
      await _fs.write(card.odPath, 'c');
    } on Object {
      // Best-effort rollback.
    }
    if (previousLevel != null && previousLevel.isNotEmpty) {
      try {
        await _fs.write(card.perfLevelPath, previousLevel);
      } on Object {
        // Best-effort rollback.
      }
    }
  }

  @override
  Future<void> dispose() async {}
}
