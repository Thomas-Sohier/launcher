// Linux implementation of [RescuePort].
//
// - `resetController()` delegates to an injected callback (typically
//   `InputPlumberInputService.reset`), failing cleanly with [RescueException]
//   when unavailable.
// - `forceStopSteam()` invokes `pkill -TERM -x steam` with fixed argv (no
//   shell). Exit code 1 (no process matched) resolves cleanly to `false`.
// - `exportConfigBackup()` asynchronously copies only the allow-listed config
//   and state files in pure Dart (never copying artwork caches) into
//   `<backupRoot>/backup-YYYYMMDD-HHMMSS/`.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/diagnostics/application/rescue_port.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

class LinuxRescue implements RescuePort {
  LinuxRescue({
    required String configDir,
    required String stateDir,
    String? backupRoot,
    Future<void> Function()? onResetController,
    CommandRunner? runner,
    DateTime Function()? clock,
  }) : _configDir = configDir,
       _stateDir = stateDir,
       _backupRoot = backupRoot ?? p.join(stateDir, 'backups'),
       _onResetController = onResetController,
       _run = runner ?? Process.run,
       _clock = clock ?? DateTime.now;

  /// Configuration file copied from `configDir`.
  static const String configFileName = 'config.toml';

  /// Allow-listed state files copied from `stateDir` (artwork cache excluded).
  static const List<String> stateFileNames = [
    'history.json',
    'play_time.json',
    'energy_log.json',
    'perf_profiles.json',
    'controller_profiles.json',
    'pad_sensors.json',
    'quick_levels.json',
    'index.json',
  ];

  final String _configDir;
  final String _stateDir;
  final String _backupRoot;
  final Future<void> Function()? _onResetController;
  final CommandRunner _run;
  final DateTime Function() _clock;

  @override
  bool get isSupported => true;

  @override
  Future<void> resetController() async {
    final reset = _onResetController;
    if (reset == null) {
      throw const RescueException('Controller reset is not available');
    }
    try {
      await reset();
    } on RescueException {
      rethrow;
    } on Object catch (e) {
      throw RescueException('$e');
    }
  }

  @override
  Future<bool> forceStopSteam() async {
    final ProcessResult result;
    try {
      result = await _run('pkill', const ['-TERM', '-x', 'steam']);
    } on ProcessException catch (e) {
      throw RescueException(e.message);
    }
    if (result.exitCode == 0) return true;
    // `pkill` exits with 1 when no process matches the criteria.
    if (result.exitCode == 1) return false;
    final reason = '${result.stderr}'.trim();
    throw RescueException(
      reason.isEmpty ? 'exit code ${result.exitCode}' : reason,
    );
  }

  @override
  Future<BackupResult> exportConfigBackup() async {
    final directoryName = _formatBackupDirName(_clock());
    final destDir = Directory(p.join(_backupRoot, directoryName));
    try {
      await destDir.create(recursive: true);
      var copied = 0;

      final configFile = File(p.join(_configDir, configFileName));
      if (await configFile.exists()) {
        await configFile.copy(p.join(destDir.path, configFileName));
        copied++;
      }

      for (final fileName in stateFileNames) {
        final stateFile = File(p.join(_stateDir, fileName));
        if (await stateFile.exists()) {
          await stateFile.copy(p.join(destDir.path, fileName));
          copied++;
        }
      }

      return BackupResult(directoryName: directoryName, fileCount: copied);
    } on FileSystemException catch (e) {
      throw RescueException(e.osError?.message ?? e.message);
    }
  }

  static String _formatBackupDirName(DateTime now) {
    String two(int v) => v.toString().padLeft(2, '0');
    final date =
        '${now.year.toString().padLeft(4, '0')}${two(now.month)}${two(now.day)}';
    final time = '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    return 'backup-$date-$time';
  }
}
