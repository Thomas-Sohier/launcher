// Linux sysfs backend for CPU maximum frequency (`cpufreq/scaling_max_freq`).
//
// Discovers cpufreq policies under `/sys/devices/system/cpu/cpufreq/policy*`
// (falling back to `cpu*/cpufreq`), skips offline CPUs, clamps requested MHz to
// hardware bounds, verifies writes by readback, and rolls back previously
// written policies if a later write fails.
// Write access is granted to the `wheel` group via
// `deploy/udev/99-switch-launcher-legion-go.rules`.
//
// All operations go through [SysfsFs] (zero `*Sync` calls).

import 'dart:io';
import 'dart:math' as math;

import 'package:launcher_hardware/src/cpu_freq_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;

final _cpuDirPattern = RegExp(r'^cpu(\d+)$');
final _policyDirPattern = RegExp(r'^policy(\d+)$');

int _trailingIndex(String path, RegExp pattern) {
  final match = pattern.firstMatch(p.basename(path));
  return match == null ? 0 : (int.tryParse(match.group(1)!) ?? 0);
}

/// Linux `ENOENT` (2), `EBUSY` (16), `ENODEV` (19): a CPU policy that went
/// offline between discovery and read/write.
bool _isOfflineError(Object error) {
  if (error is! FileSystemException) return false;
  final code = error.osError?.errorCode;
  return code == 2 || code == 16 || code == 19;
}

class LinuxCpuFreq implements CpuFreqPort {
  LinuxCpuFreq({
    this.basePath = defaultBasePath,
    SysfsFs fs = const LinuxSysfsFs(),
  }) : _fs = fs;

  static const defaultBasePath = '/sys/devices/system/cpu';

  final String basePath;
  final SysfsFs _fs;

  Future<List<String>> _resolvePolicyDirs() async {
    final cpufreqDir = p.join(basePath, 'cpufreq');
    final policyEntries = await _fs.listDirs(cpufreqDir);
    final policyDirs = <String>[
      for (final entry in policyEntries)
        if (_policyDirPattern.hasMatch(p.basename(entry)) &&
            await _fs.exists(p.join(entry, 'scaling_max_freq')))
          entry,
    ];
    if (policyDirs.isNotEmpty) {
      policyDirs.sort((a, b) {
        final cmp = _trailingIndex(
          a,
          _policyDirPattern,
        ).compareTo(_trailingIndex(b, _policyDirPattern));
        return cmp != 0 ? cmp : a.compareTo(b);
      });
      return policyDirs;
    }

    final cpuEntries = await _fs.listDirs(basePath);
    final cpuDirs = <String>[
      for (final entry in cpuEntries)
        if (_cpuDirPattern.hasMatch(p.basename(entry)) &&
            await _fs.exists(p.join(entry, 'cpufreq', 'scaling_max_freq')))
          entry,
    ];
    cpuDirs.sort((a, b) {
      final cmp = _trailingIndex(
        a,
        _cpuDirPattern,
      ).compareTo(_trailingIndex(b, _cpuDirPattern));
      return cmp != 0 ? cmp : a.compareTo(b);
    });
    return [for (final dir in cpuDirs) p.join(dir, 'cpufreq')];
  }

  Future<bool> _isCpuOnlineFileZero(String cpuDir) async {
    final onlinePath = p.join(cpuDir, 'online');
    if (!await _fs.exists(onlinePath)) return false;
    try {
      final raw = await _fs.read(onlinePath);
      return raw?.trim() == '0';
    } on Object {
      return false;
    }
  }

  Future<bool> _isPolicyOffline(String policyDir) async {
    final name = p.basename(policyDir);
    if (name == 'cpufreq') {
      return _isCpuOnlineFileZero(p.dirname(policyDir));
    }

    final policyMatch = _policyDirPattern.firstMatch(name);
    if (policyMatch == null) return false;

    final affectedCpusPath = p.join(policyDir, 'affected_cpus');
    if (await _fs.exists(affectedCpusPath)) {
      try {
        final raw = await _fs.read(affectedCpusPath);
        final trimmed = raw?.trim() ?? '';
        if (trimmed.isEmpty) return true;
        final cpuIndices = trimmed.split(RegExp(r'\s+'));
        var anyOnline = false;
        for (final index in cpuIndices) {
          if (int.tryParse(index) == null) continue;
          if (!await _isCpuOnlineFileZero(p.join(basePath, 'cpu$index'))) {
            anyOnline = true;
            break;
          }
        }
        return !anyOnline;
      } on Object {
        // Fall through to cpuN/online check.
      }
    }

    final policyIndex = policyMatch.group(1)!;
    return _isCpuOnlineFileZero(p.join(basePath, 'cpu$policyIndex'));
  }

  Future<int?> _readKhz(String path) async {
    final raw = await _fs.read(path);
    if (raw == null) return null;
    final parsed = int.tryParse(raw.trim());
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  @override
  Future<bool> isAvailable() async {
    final policies = await _resolvePolicyDirs();
    for (final dir in policies) {
      if (await _isPolicyOffline(dir)) continue;
      final scalingPath = p.join(dir, 'scaling_max_freq');
      final minPath = p.join(dir, 'cpuinfo_min_freq');
      final maxPath = p.join(dir, 'cpuinfo_max_freq');
      if (await _fs.exists(scalingPath) &&
          await _fs.isWritable(scalingPath) &&
          await _fs.exists(minPath) &&
          await _fs.exists(maxPath)) {
        return true;
      }
    }
    return false;
  }

  @override
  Future<CpuFreqRange?> read() async {
    if (!await isAvailable()) return null;
    final policies = await _resolvePolicyDirs();
    int? minKhz;
    int? maxKhz;
    int? currentMaxKhz;

    try {
      for (final dir in policies) {
        if (await _isPolicyOffline(dir)) continue;
        final policyMin = await _readKhz(p.join(dir, 'cpuinfo_min_freq'));
        final policyMax = await _readKhz(p.join(dir, 'cpuinfo_max_freq'));
        final policyCurrent = await _readKhz(p.join(dir, 'scaling_max_freq'));
        if (policyMin == null || policyMax == null || policyCurrent == null) {
          continue;
        }
        minKhz = minKhz == null ? policyMin : math.min(minKhz, policyMin);
        maxKhz = maxKhz == null ? policyMax : math.max(maxKhz, policyMax);
        currentMaxKhz = currentMaxKhz == null
            ? policyCurrent
            : math.max(currentMaxKhz, policyCurrent);
      }
    } on FileSystemException catch (e) {
      throw CpuFreqException('Could not read CPU frequency: ${e.message}');
    } on Object catch (e) {
      throw CpuFreqException('Could not read CPU frequency: $e');
    }

    if (minKhz == null || maxKhz == null || currentMaxKhz == null) return null;
    return CpuFreqRange(
      minMhz: minKhz ~/ 1000,
      maxMhz: maxKhz ~/ 1000,
      currentMaxMhz: currentMaxKhz ~/ 1000,
    );
  }

  @override
  Future<void> setMaxFreqMhz(int? mhz) async {
    if (!await isAvailable()) {
      throw const CpuFreqException('CPU frequency control is not available');
    }
    final policies = await _resolvePolicyDirs();
    final originals = <String, String>{};
    final changed = <String>[];
    var matchedAny = false;
    Object? failure;

    for (final dir in policies) {
      if (await _isPolicyOffline(dir)) continue;
      final scalingPath = p.join(dir, 'scaling_max_freq');
      final minKhz = await _readKhz(p.join(dir, 'cpuinfo_min_freq'));
      final maxKhz = await _readKhz(p.join(dir, 'cpuinfo_max_freq'));
      if (minKhz == null || maxKhz == null) continue;

      final int targetKhz;
      if (mhz == null) {
        targetKhz = maxKhz;
      } else {
        final clampedMhz = mhz.clamp(minKhz ~/ 1000, maxKhz ~/ 1000);
        targetKhz = (clampedMhz * 1000).clamp(minKhz, maxKhz);
      }
      final targetStr = '$targetKhz';

      String? current;
      try {
        final raw = await _fs.read(scalingPath);
        if (raw != null && raw.trim().isNotEmpty) {
          current = raw.trim();
        }
      } on Object catch (e) {
        if (_isOfflineError(e)) continue;
      }

      if (current != null) {
        originals[scalingPath] = current;
        if (current == targetStr) {
          matchedAny = true;
          continue;
        }
      }

      try {
        await _fs.write(scalingPath, targetStr);
        changed.add(scalingPath);
        matchedAny = true;
      } on Object catch (e) {
        if (_isOfflineError(e) && await _isTargetOffline(scalingPath)) {
          continue;
        }
        failure = e;
        break;
      }

      if (current != null) {
        try {
          final actualRaw = (await _fs.read(scalingPath))?.trim() ?? '';
          if (actualRaw.isEmpty) {
            if (await _isPolicyOffline(dir)) {
              changed.remove(scalingPath);
              continue;
            }
            failure = CpuFreqException(
              'CPU frequency readback unreadable on $scalingPath',
            );
            break;
          }
          final actualKhz = int.tryParse(actualRaw);
          if (actualKhz == null ||
              actualKhz <= 0 ||
              actualKhz < minKhz ||
              actualKhz > maxKhz) {
            failure = CpuFreqException(
              'CPU frequency readback out of bounds on $scalingPath: '
              'got $actualRaw (expected within [$minKhz, $maxKhz])',
            );
            break;
          }
        } on Object catch (e) {
          if (_isOfflineError(e)) {
            changed.remove(scalingPath);
            continue;
          }
          failure = e;
          break;
        }
      }
    }

    if (failure != null) {
      await _rollback(changed, originals);
      if (failure is CpuFreqException) throw failure;
      if (failure is FileSystemException) {
        throw CpuFreqException(
          'Could not set CPU max frequency: ${failure.message}',
        );
      }
      throw CpuFreqException('Could not set CPU max frequency: $failure');
    }

    if (!matchedAny) {
      throw const CpuFreqException(
        'Could not set CPU max frequency: no online CPU policies',
      );
    }
  }

  Future<bool> _isTargetOffline(String target) async {
    try {
      final raw = await _fs.read(target);
      return raw == null || raw.trim().isEmpty;
    } on Object catch (e) {
      return _isOfflineError(e);
    }
  }

  Future<void> _rollback(
    List<String> changed,
    Map<String, String> originals,
  ) async {
    for (final target in changed.reversed) {
      final original = originals[target];
      if (original == null) continue;
      try {
        final current = (await _fs.read(target))?.trim();
        if (current == original) continue;
      } on Object {
        // Proceed with rollback write if unreadable.
      }
      try {
        await _fs.write(target, original);
      } on Object {
        // Best-effort rollback: keep restoring remaining policies.
      }
    }
  }

  @override
  Future<void> dispose() async {}
}
