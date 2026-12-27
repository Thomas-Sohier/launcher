// Linux backend for system health diagnostics.
//
// Checks InputPlumber, compositor (gamescope / Sway), NetworkManager, UPower,
// `umu-run`, MAKO (`mako-launch`), memory cgroup controller, and root storage
// free space. All side effects (process runner, file reads, path checks, env,
// InputPlumber status) are injectable so tests run deterministically on any OS.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/diagnostics/application/system_health_port.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

typedef AsyncFileReader = Future<String?> Function(String path);
typedef AsyncPathExists = Future<bool> Function(String path);
typedef AsyncDirNonEmpty = Future<bool> Function(String path);

class LinuxSystemHealth implements SystemHealthPort {
  LinuxSystemHealth({
    CommandRunner? runner,
    AsyncFileReader? readFile,
    AsyncPathExists? fileExists,
    AsyncDirNonEmpty? directoryHasEntries,
    Map<String, String>? environment,
    bool Function()? isInputPlumberAvailable,
    String root = '/',
    this.diskPath = '/',
  }) : _run = runner ?? Process.run,
       _readFile = readFile ?? _defaultReadFile,
       _fileExists = fileExists ?? _defaultFileExists,
       _directoryHasEntries =
           directoryHasEntries ?? _defaultDirectoryHasEntries,
       _environment = environment ?? Platform.environment,
       _isInputPlumberAvailable = isInputPlumberAvailable ?? _alwaysFalse,
       _root = root;

  /// Storage warning threshold: less than 10% free OR less than 5 GB free.
  static const double minFreeRatio = 0.10;
  static const int minFreeBytes = 5 * 1000 * 1000 * 1000;

  final CommandRunner _run;
  final AsyncFileReader _readFile;
  final AsyncPathExists _fileExists;
  final AsyncDirNonEmpty _directoryHasEntries;
  final Map<String, String> _environment;
  final bool Function() _isInputPlumberAvailable;
  final String _root;
  final String diskPath;

  static bool _alwaysFalse() => false;

  static Future<String?> _defaultReadFile(String path) async {
    try {
      return await File(path).readAsString();
    } on FileSystemException {
      return null;
    }
  }

  static Future<bool> _defaultFileExists(String path) => File(path).exists();

  static Future<bool> _defaultDirectoryHasEntries(String path) async {
    try {
      final dir = Directory(path);
      if (!await dir.exists()) return false;
      return !await dir.list().isEmpty;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<List<HealthCheckItem>> runChecks() async {
    final checks = await Future.wait<HealthCheckItem>([
      Future<HealthCheckItem>.value(_checkInputPlumber()),
      Future<HealthCheckItem>.value(_checkCompositor()),
      _checkNetworkManager(),
      _checkUPower(),
      _checkUmuRun(),
      _checkMako(),
      _checkCgroupMemory(),
      _checkStorage(),
    ]);
    return List<HealthCheckItem>.unmodifiable(checks);
  }

  HealthCheckItem _checkInputPlumber() {
    final active = _isInputPlumberAvailable();
    return HealthCheckItem(
      service: HealthService.inputPlumber,
      status: active ? HealthStatus.ok : HealthStatus.unavailable,
      detail: HealthStateDetail(
        active ? HealthState.active : HealthState.inactive,
      ),
    );
  }

  HealthCheckItem _checkCompositor() {
    if (isGamescopeSession(_environment)) {
      return const HealthCheckItem(
        service: HealthService.compositor,
        status: HealthStatus.ok,
        detail: HealthNameDetail('gamescope'),
      );
    }
    final swaySock = _environment['SWAYSOCK'];
    if (swaySock != null && swaySock.isNotEmpty) {
      return const HealthCheckItem(
        service: HealthService.compositor,
        status: HealthStatus.ok,
        detail: HealthNameDetail('Sway'),
      );
    }
    return const HealthCheckItem(
      service: HealthService.compositor,
      status: HealthStatus.warning,
      detail: HealthStateDetail(HealthState.notDetected),
    );
  }

  Future<HealthCheckItem> _checkNetworkManager() async {
    try {
      final result = await _run('nmcli', const ['general', 'status']);
      if (result.exitCode == 0) {
        return const HealthCheckItem(
          service: HealthService.networkManager,
          status: HealthStatus.ok,
          detail: HealthStateDetail(HealthState.available),
        );
      }
      return const HealthCheckItem(
        service: HealthService.networkManager,
        status: HealthStatus.warning,
        detail: HealthStateDetail(HealthState.inactive),
      );
    } on ProcessException {
      return const HealthCheckItem(
        service: HealthService.networkManager,
        status: HealthStatus.unavailable,
        detail: HealthStateDetail(HealthState.notInstalled),
      );
    }
  }

  Future<HealthCheckItem> _checkUPower() async {
    try {
      final result = await _run('upower', const ['--version']);
      if (result.exitCode == 0) {
        return const HealthCheckItem(
          service: HealthService.uPower,
          status: HealthStatus.ok,
          detail: HealthStateDetail(HealthState.available),
        );
      }
    } on ProcessException {
      // Fall back to sysfs power_supply below.
    }
    final powerSupplyPath = p.join(_root, 'sys', 'class', 'power_supply');
    if (await _directoryHasEntries(powerSupplyPath)) {
      return const HealthCheckItem(
        service: HealthService.uPower,
        status: HealthStatus.ok,
        detail: HealthNameDetail('Sysfs'),
      );
    }
    return const HealthCheckItem(
      service: HealthService.uPower,
      status: HealthStatus.unavailable,
      detail: HealthStateDetail(HealthState.unavailable),
    );
  }

  Future<HealthCheckItem> _checkUmuRun() async {
    final found = await _findInPath('umu-run');
    return HealthCheckItem(
      service: HealthService.umuRun,
      status: found ? HealthStatus.ok : HealthStatus.unavailable,
      detail: HealthStateDetail(
        found ? HealthState.detected : HealthState.notInstalled,
      ),
    );
  }

  Future<HealthCheckItem> _checkMako() async {
    final home = _environment['HOME'];
    final extraDirs = <String>[
      if (home != null && home.isNotEmpty) p.join(home, '.local', 'bin'),
    ];
    final found = await _findInPath('mako-launch', extraDirs: extraDirs);
    return HealthCheckItem(
      service: HealthService.mako,
      status: found ? HealthStatus.ok : HealthStatus.unavailable,
      detail: HealthStateDetail(
        found ? HealthState.detected : HealthState.notInstalled,
      ),
    );
  }

  Future<HealthCheckItem> _checkCgroupMemory() async {
    final content = await _readFile(
      p.join(_root, 'sys', 'fs', 'cgroup', 'cgroup.controllers'),
    );
    if (content == null) {
      return const HealthCheckItem(
        service: HealthService.memoryCgroup,
        status: HealthStatus.unavailable,
        detail: HealthStateDetail(HealthState.unavailable),
      );
    }
    final controllers = content
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty);
    final enabled = controllers.contains('memory');
    return HealthCheckItem(
      service: HealthService.memoryCgroup,
      status: enabled ? HealthStatus.ok : HealthStatus.warning,
      detail: HealthStateDetail(
        enabled ? HealthState.enabled : HealthState.disabled,
      ),
    );
  }

  Future<HealthCheckItem> _checkStorage() async {
    final String output;
    try {
      output = await _run.checked(['df', '-P', '-k', diskPath]);
    } on CommandException {
      return const HealthCheckItem(
        service: HealthService.storage,
        status: HealthStatus.error,
        detail: HealthStateDetail(HealthState.unavailable),
      );
    }
    final lines = output
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    for (final line in lines.skip(1)) {
      final fields = line.split(RegExp(r'\s+'));
      if (fields.length < 4) continue;
      final totalKiB = int.tryParse(fields[1]);
      final freeKiB = int.tryParse(fields[3]);
      if (totalKiB == null || freeKiB == null || totalKiB <= 0) continue;
      final totalBytes = totalKiB * 1024;
      final freeBytes = freeKiB * 1024;
      final freeRatio = freeBytes / totalBytes;
      final freePercent = (freeRatio * 100).round().clamp(0, 100);
      final low = freeRatio < minFreeRatio || freeBytes < minFreeBytes;
      return HealthCheckItem(
        service: HealthService.storage,
        status: low ? HealthStatus.warning : HealthStatus.ok,
        detail: HealthFreeSpace(freeBytes: freeBytes, freePercent: freePercent),
      );
    }
    return const HealthCheckItem(
      service: HealthService.storage,
      status: HealthStatus.error,
      detail: HealthStateDetail(HealthState.unavailable),
    );
  }

  Future<bool> _findInPath(
    String executable, {
    List<String> extraDirs = const [],
  }) async {
    final pathEnv = _environment['PATH'] ?? '';
    final dirs = <String>[
      ...extraDirs,
      ...pathEnv.split(':').where((dir) => dir.isNotEmpty),
    ];
    for (final dir in dirs) {
      if (await _fileExists(p.join(dir, executable))) {
        return true;
      }
    }
    return false;
  }
}
