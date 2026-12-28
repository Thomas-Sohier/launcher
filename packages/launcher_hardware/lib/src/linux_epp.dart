// Linux sysfs backend for `amd_pstate_epp` / cpufreq
// `energy_performance_preference`.
//
// Discovers cpufreq policies under `/sys/devices/system/cpu/cpufreq/policy*`
// (falling back to `cpu*/cpufreq`), skips offline CPUs, verifies writes by
// readback, and rolls back previously written policies if a later write fails.
// Write access is granted to the `wheel` group via
// `deploy/udev/99-switch-launcher-legion-go.rules`.
//
// All operations go through [SysfsFs] (zero `*Sync` calls).

import 'dart:io';

import 'package:launcher_hardware/src/epp_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;

typedef EppReadFile = Future<String> Function(String path);
typedef EppWriteFile = Future<void> Function(String path, String value);
typedef EppFileExists = Future<bool> Function(String path);
typedef EppFileWritable = Future<bool> Function(String path);
typedef EppListCpuDirs = Future<List<String>> Function(String basePath);

final _cpuDirPattern = RegExp(r'^cpu(\d+)$');
final _policyDirPattern = RegExp(r'^policy(\d+)$');

int _trailingIndex(String path, RegExp pattern) {
  final match = pattern.firstMatch(p.basename(path));
  return match == null ? 0 : (int.tryParse(match.group(1)!) ?? 0);
}

Future<List<String>> _defaultListMatchingDirs(
  String parentPath,
  RegExp pattern,
) async {
  final dir = Directory(parentPath);
  if (!await dir.exists()) return const [];
  final dirs = <String>[];
  await for (final entity in dir.list(followLinks: false)) {
    if (entity is Directory && pattern.hasMatch(p.basename(entity.path))) {
      dirs.add(entity.path);
    }
  }
  dirs.sort((a, b) {
    final cmp = _trailingIndex(
      a,
      pattern,
    ).compareTo(_trailingIndex(b, pattern));
    return cmp != 0 ? cmp : a.compareTo(b);
  });
  return dirs;
}

Future<List<String>> _defaultListCpuDirs(String basePath) =>
    _defaultListMatchingDirs(basePath, _cpuDirPattern);

Future<List<String>> _defaultListPolicyDirs(String cpufreqPath) =>
    _defaultListMatchingDirs(cpufreqPath, _policyDirPattern);

/// Linux `ENOENT` (2), `EBUSY` (16), `ENODEV` (19): a CPU policy that went
/// offline between discovery and read/write.
bool _isOfflineError(Object error) {
  if (error is! FileSystemException) return false;
  final code = error.osError?.errorCode;
  return code == 2 || code == 16 || code == 19;
}

class LinuxEpp implements EppPort {
  LinuxEpp({
    this.basePath = defaultBasePath,
    SysfsFs fs = const LinuxSysfsFs(),
    EppReadFile? readFile,
    EppWriteFile? writeFile,
    EppFileExists? exists,
    EppFileWritable? isWritable,
    EppListCpuDirs? listCpuDirs,
    EppListCpuDirs? listPolicyDirs,
  }) : _fs = fs,
       _read = readFile ?? ((path) async => (await fs.read(path)) ?? ''),
       _write = writeFile ?? fs.write,
       _existsOverride = exists,
       _isWritableOverride = isWritable,
       _listCpuDirs = listCpuDirs ?? _defaultListCpuDirs,
       _listPolicyDirs =
           listPolicyDirs ??
           (listCpuDirs != null
               ? (_) async => const []
               : _defaultListPolicyDirs);

  static const defaultBasePath = '/sys/devices/system/cpu';

  /// Safe fallback preferences when `energy_performance_available_preferences`
  /// cannot be read.
  static const fallbackPreferences = <String>[
    'power',
    'balance_power',
    'balance_performance',
    'performance',
  ];

  final String basePath;
  final SysfsFs _fs;
  final EppReadFile _read;
  final EppWriteFile _write;
  final EppFileExists? _existsOverride;
  final EppFileWritable? _isWritableOverride;
  final EppListCpuDirs _listCpuDirs;
  final EppListCpuDirs _listPolicyDirs;

  Future<bool> _existsAsync(String path) async {
    final override = _existsOverride;
    if (override != null) return override(path);
    return _fs.exists(path);
  }

  Future<bool> _isWritableAsync(String path) async {
    final override = _isWritableOverride;
    if (override != null) return override(path);
    if (_existsOverride != null) return true;
    return _fs.isWritable(path);
  }

  Future<bool> _isAvailableAsync() async =>
      await _existsAsync(_cpu0PrefPath) &&
      await _isWritableAsync(_cpu0PrefPath);

  String get _cpu0PrefPath =>
      p.join(basePath, 'cpu0', 'cpufreq', 'energy_performance_preference');

  String get _cpu0AvailablePath => p.join(
    basePath,
    'cpu0',
    'cpufreq',
    'energy_performance_available_preferences',
  );

  @override
  Future<bool> isAvailable() => _isAvailableAsync();

  /// Preferences reported by `energy_performance_available_preferences` that
  /// cannot actually be written back to sysfs (`amd_pstate_epp` returns EINVAL
  /// for `custom`, which is a read-only sentinel).
  static const _unwritablePreferences = <String>{'custom'};

  @override
  Future<List<String>> availablePreferences() async {
    if (!await _existsAsync(_cpu0AvailablePath)) return fallbackPreferences;
    try {
      final raw = (await _read(_cpu0AvailablePath)).trim();
      if (raw.isEmpty) return fallbackPreferences;
      final seen = <String>{};
      final prefs = <String>[];
      for (final token in raw.split(RegExp(r'\s+'))) {
        if (token.isNotEmpty &&
            !_unwritablePreferences.contains(token) &&
            seen.add(token)) {
          prefs.add(token);
        }
      }
      return prefs.isEmpty ? fallbackPreferences : List.unmodifiable(prefs);
    } on FileSystemException catch (e) {
      throw EppException(
        'Could not read available EPP preferences: ${e.message}',
      );
    } on Object catch (e) {
      throw EppException('Could not read available EPP preferences: $e');
    }
  }

  Future<List<String>> _resolveTargets() async {
    final policyDirs = await _listPolicyDirs(p.join(basePath, 'cpufreq'));
    final policyTargets = <String>[
      for (final dir in policyDirs)
        if (await _existsAsync(p.join(dir, 'energy_performance_preference')))
          p.join(dir, 'energy_performance_preference'),
    ];
    if (policyTargets.isNotEmpty) return policyTargets;

    final cpuDirs = await _listCpuDirs(basePath);
    final cpuTargets = <String>[
      for (final dir in cpuDirs)
        if (await _existsAsync(
          p.join(dir, 'cpufreq', 'energy_performance_preference'),
        ))
          p.join(dir, 'cpufreq', 'energy_performance_preference'),
    ];
    if (cpuTargets.isNotEmpty) return cpuTargets;
    return [_cpu0PrefPath];
  }

  Future<bool> _isCpuOffline(String targetPath) async {
    final parent = p.dirname(targetPath);
    if (p.basename(parent) != 'cpufreq') return false;
    final onlinePath = p.join(p.dirname(parent), 'online');
    if (!await _existsAsync(onlinePath)) return false;
    try {
      return (await _read(onlinePath)).trim() == '0';
    } on Object {
      return false;
    }
  }

  @override
  Future<String?> read() async {
    if (!await _isAvailableAsync()) return null;
    try {
      final raw = (await _read(_cpu0PrefPath)).trim();
      return raw.isEmpty ? null : raw;
    } on FileSystemException catch (e) {
      throw EppException('Could not read EPP preference: ${e.message}');
    } on Object catch (e) {
      throw EppException('Could not read EPP preference: $e');
    }
  }

  @override
  Future<void> setPreference(String pref) async {
    if (!await _isAvailableAsync()) return;
    final allowed = await availablePreferences();
    if (!allowed.contains(pref)) {
      throw EppException('Unsupported EPP preference: $pref');
    }

    final targets = await _resolveTargets();
    final originals = <String, String>{};
    final changed = <String>[];
    var matchedAny = false;
    Object? failure;

    for (final target in targets) {
      if (await _isCpuOffline(target)) continue;
      String? current;
      try {
        final raw = (await _read(target)).trim();
        // [SysfsFs] reports a failed read as null, hence empty here.
        if (raw.isNotEmpty) current = raw;
      } on Object catch (e) {
        if (_isOfflineError(e)) continue;
        // Unreadable before write: still attempt the write so real permission
        // errors are reported cleanly.
      }
      if (current != null) {
        originals[target] = current;
        if (current == pref) {
          matchedAny = true;
          continue;
        }
      }
      try {
        await _write(target, pref);
        changed.add(target);
        matchedAny = true;
      } on Object catch (e) {
        if (_isOfflineError(e) && await _isTargetOffline(target)) {
          continue;
        }
        failure = e;
        break;
      }
      // Verify readback when the target was readable before writing.
      if (current != null) {
        try {
          final actual = (await _read(target)).trim();
          if (actual.isEmpty) {
            // Went offline right after the write.
            changed.remove(target);
            continue;
          }
          final ok = pref == 'default'
              ? allowed.contains(actual)
              : actual == pref;
          if (!ok) {
            failure = EppException(
              'EPP readback mismatch on $target: expected $pref, got $actual',
            );
            break;
          }
        } on Object catch (e) {
          if (_isOfflineError(e)) {
            changed.remove(target);
            continue;
          }
          failure = e;
          break;
        }
      }
    }

    if (failure != null) {
      await _rollback(changed, originals);
      if (failure is EppException) throw failure;
      if (failure is FileSystemException) {
        throw EppException('Could not set EPP preference: ${failure.message}');
      }
      throw EppException('Could not set EPP preference: $failure');
    }

    if (!matchedAny) {
      throw const EppException(
        'Could not set EPP preference: no online CPU policies',
      );
    }
  }

  /// An offline policy cannot be read: an error, or nothing through [SysfsFs].
  Future<bool> _isTargetOffline(String target) async {
    try {
      return (await _read(target)).trim().isEmpty;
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
        final current = (await _read(target)).trim();
        if (current == original) continue;
      } on Object {
        // Proceed with rollback write if unreadable.
      }
      try {
        await _write(target, original);
      } on Object {
        // Best-effort rollback: keep restoring remaining policies.
      }
    }
  }

  @override
  Future<void> dispose() async {}
}
