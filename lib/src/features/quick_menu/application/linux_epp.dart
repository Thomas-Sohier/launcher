// Linux sysfs backend for `amd_pstate_epp` / cpufreq
// `energy_performance_preference`.
//
// Writes the chosen preference to every
// `/sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference`.
// Write access is granted to the `wheel` group via
// `deploy/udev/99-switch-launcher-legion-go.rules`.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/quick_menu/application/epp_port.dart';

typedef EppReadFile = Future<String> Function(String path);
typedef EppWriteFile = Future<void> Function(String path, String value);
typedef EppFileExists = bool Function(String path);
typedef EppListCpuDirs = Future<List<String>> Function(String basePath);

Future<String> _defaultRead(String path) => File(path).readAsString();
Future<void> _defaultWrite(String path, String value) =>
    File(path).writeAsString(value);
bool _defaultExists(String path) => File(path).existsSync();

final _cpuDirPattern = RegExp(r'^cpu\d+$');

Future<List<String>> _defaultListCpuDirs(String basePath) async {
  final dir = Directory(basePath);
  if (!dir.existsSync()) return const [];
  final dirs = <String>[];
  await for (final entity in dir.list(followLinks: false)) {
    if (entity is Directory &&
        _cpuDirPattern.hasMatch(p.basename(entity.path))) {
      dirs.add(entity.path);
    }
  }
  dirs.sort();
  return dirs;
}

class LinuxEpp implements EppPort {
  LinuxEpp({
    this.basePath = defaultBasePath,
    EppReadFile? readFile,
    EppWriteFile? writeFile,
    EppFileExists? exists,
    EppListCpuDirs? listCpuDirs,
  }) : _read = readFile ?? _defaultRead,
       _write = writeFile ?? _defaultWrite,
       _exists = exists ?? _defaultExists,
       _listCpuDirs = listCpuDirs ?? _defaultListCpuDirs;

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
  final EppReadFile _read;
  final EppWriteFile _write;
  final EppFileExists _exists;
  final EppListCpuDirs _listCpuDirs;

  String get _cpu0PrefPath =>
      p.join(basePath, 'cpu0', 'cpufreq', 'energy_performance_preference');

  String get _cpu0AvailablePath => p.join(
    basePath,
    'cpu0',
    'cpufreq',
    'energy_performance_available_preferences',
  );

  @override
  bool isAvailable() => _exists(_cpu0PrefPath);

  @override
  Future<List<String>> availablePreferences() async {
    if (!_exists(_cpu0AvailablePath)) return fallbackPreferences;
    try {
      final raw = (await _read(_cpu0AvailablePath)).trim();
      if (raw.isEmpty) return fallbackPreferences;
      final seen = <String>{};
      final prefs = <String>[];
      for (final token in raw.split(RegExp(r'\s+'))) {
        if (token.isNotEmpty && seen.add(token)) prefs.add(token);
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

  @override
  Future<String?> read() async {
    if (!isAvailable()) return null;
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
    if (!isAvailable()) return;
    final allowed = await availablePreferences();
    if (!allowed.contains(pref)) {
      throw EppException('Unsupported EPP preference: $pref');
    }
    try {
      final cpuDirs = await _listCpuDirs(basePath);
      final targets = <String>[
        for (final dir in cpuDirs)
          if (_exists(p.join(dir, 'cpufreq', 'energy_performance_preference')))
            p.join(dir, 'cpufreq', 'energy_performance_preference'),
      ];
      if (targets.isEmpty) {
        await _write(_cpu0PrefPath, pref);
        return;
      }
      for (final target in targets) {
        await _write(target, pref);
      }
    } on EppException {
      rethrow;
    } on FileSystemException catch (e) {
      throw EppException('Could not set EPP preference: ${e.message}');
    } on Object catch (e) {
      throw EppException('Could not set EPP preference: $e');
    }
  }

  @override
  Future<void> dispose() async {}
}
