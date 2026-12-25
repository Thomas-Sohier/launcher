import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

final _scriptPath = p.join(
  Directory.current.path,
  'deploy',
  'bazzite',
  'start-embedder.sh',
);

const _kInterceptModeArgs =
    '--system set-property org.shadowblip.InputPlumber '
    '/org/shadowblip/InputPlumber/CompositeDevice0 '
    'org.shadowblip.Input.CompositeDevice InterceptMode u 1';

const _kSwitchToDesktopArgs =
    '--user call com.steampowered.SteamOSManager1 '
    '/com/steampowered/SteamOSManager1 '
    'com.steampowered.SteamOSManager1.SessionManagement1 SwitchToDesktopMode';

Future<void> _writeExecutable(String filePath, String contents) async {
  final file = File(filePath);
  await file.parent.create(recursive: true);
  await file.writeAsString(contents);
  final chmod = await Process.run('chmod', ['+x', filePath]);
  if (chmod.exitCode != 0) {
    fail('chmod +x $filePath failed: ${chmod.stderr}');
  }
}

final class _ScriptHarness {
  _ScriptHarness._({
    required this.root,
    required this.fakeBinDir,
    required this.embedderDir,
    required this.stateDir,
    required this.runtimeDir,
    required this.busctlLog,
    required this.gamescopectlLog,
    required this.runsLog,
  });

  final Directory root;
  final String fakeBinDir;
  final String embedderDir;
  final String stateDir;
  final String runtimeDir;
  final File busctlLog;
  final File gamescopectlLog;
  final File runsLog;

  String get prevEmbedderDir => '$embedderDir.prev';
  String get failedEmbedderDir => '$embedderDir.failed';
  File get updatePendingFile => File(p.join(stateDir, 'update_pending'));
  File get bootFailuresFile => File(p.join(stateDir, 'boot_failures'));
  File get bootOkFile => File(p.join(stateDir, 'boot_ok'));

  static Future<_ScriptHarness> create() async {
    final root = await Directory.systemTemp.createTemp(
      'start_embedder_script_test_',
    );
    final fakeBinDir = p.join(root.path, 'bin');
    final embedderDir = p.join(root.path, 'embedder');
    final stateDir = p.join(root.path, 'state');
    final runtimeDir = p.join(root.path, 'runtime');
    final busctlLog = File(p.join(root.path, 'busctl.log'));
    final gamescopectlLog = File(p.join(root.path, 'gamescopectl.log'));
    final runsLog = File(p.join(root.path, 'runs.log'));

    await Directory(fakeBinDir).create(recursive: true);
    await Directory(embedderDir).create(recursive: true);
    await Directory(stateDir).create(recursive: true);
    await Directory(runtimeDir).create(recursive: true);

    await _writeExecutable(
      p.join(fakeBinDir, 'busctl'),
      '#!/usr/bin/env bash\n'
      'printf \'%s\\n\' "\$*" >> "${busctlLog.path}"\n',
    );
    await _writeExecutable(
      p.join(fakeBinDir, 'gamescopectl'),
      '#!/usr/bin/env bash\n'
      'printf \'%s\\n\' "\$*" >> "${gamescopectlLog.path}"\n',
    );

    return _ScriptHarness._(
      root: root,
      fakeBinDir: fakeBinDir,
      embedderDir: embedderDir,
      stateDir: stateDir,
      runtimeDir: runtimeDir,
      busctlLog: busctlLog,
      gamescopectlLog: gamescopectlLog,
      runsLog: runsLog,
    );
  }

  Future<void> writeEmbedder(String scriptBody, {bool prev = false}) async {
    final dir = prev ? prevEmbedderDir : embedderDir;
    await _writeExecutable(
      p.join(dir, 'switch_launcher_embedder'),
      '#!/usr/bin/env bash\n$scriptBody\n',
    );
  }

  Future<ProcessResult> run({int minHealthySeconds = 10}) {
    final basePath = Platform.environment['PATH'] ?? '/usr/bin:/bin';
    return Process.run(
      'bash',
      [_scriptPath],
      environment: {
        'HOME': root.path,
        'PATH': '$fakeBinDir:$basePath',
        'XDG_RUNTIME_DIR': runtimeDir,
        'SWITCH_LAUNCHER_EMBEDDER_DIR': embedderDir,
        'SWITCH_LAUNCHER_DAEMON_BIN': p.join(root.path, 'missing-daemon'),
        'SWITCH_LAUNCHER_STATE_DIR': stateDir,
        'SWITCH_LAUNCHER_MIN_HEALTHY_SECONDS': '$minHealthySeconds',
      },
    );
  }

  List<String> readLines(File file) {
    if (!file.existsSync()) return const [];
    return file
        .readAsLinesSync()
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }

  Future<void> dispose() async {
    if (root.existsSync()) {
      await root.delete(recursive: true);
    }
  }
}

void main() {
  group(
    'deploy/bazzite/start-embedder.sh',
    skip: Platform.isLinux ? false : 'Linux-only shell script',
    () {
      late _ScriptHarness harness;

      setUp(() async {
        harness = await _ScriptHarness.create();
      });

      tearDown(() async {
        await harness.dispose();
      });

      test(
        'normal exit 0 restores InputPlumber and screens without rollback or desktop fallback',
        () async {
          await harness.writeEmbedder(
            'printf "ok\\n" >> "${harness.runsLog.path}"\nexit 0',
          );
          await harness.writeEmbedder('exit 0', prev: true);
          await harness.updatePendingFile.writeAsString('0.2.0\n');
          await harness.bootFailuresFile.writeAsString('1\n');

          final result = await harness.run();

          expect(result.exitCode, 0, reason: '${result.stderr}');
          expect(harness.readLines(harness.runsLog), ['ok']);
          final busctlCalls = harness.readLines(harness.busctlLog);
          expect(busctlCalls, contains(_kInterceptModeArgs));
          expect(busctlCalls, isNot(contains(_kSwitchToDesktopArgs)));

          final gamescopeCalls = harness.readLines(harness.gamescopectlLog);
          expect(
            gamescopeCalls,
            containsAll([
              'drm_sleep_internal_screen 0',
              'drm_sleep_external_screen 0',
            ]),
          );
          expect(Directory(harness.prevEmbedderDir).existsSync(), isTrue);
          expect(Directory(harness.failedEmbedderDir).existsSync(), isFalse);
          expect(harness.bootFailuresFile.existsSync(), isFalse);
        },
      );

      test(
        '2 fast crashes with update_pending and .prev roll back and relaunch healthy bundle',
        () async {
          await harness.writeEmbedder(
            'printf "broken\\n" >> "${harness.runsLog.path}"\nexit 1',
          );
          await harness.writeEmbedder(
            'printf "healthy\\n" >> "${harness.runsLog.path}"\nexit 0',
            prev: true,
          );
          await harness.updatePendingFile.writeAsString('0.2.0\n');

          // First fast crash: records failure 1 and exits for systemd retry.
          final first = await harness.run();
          expect(first.exitCode, 1);
          expect(harness.readLines(harness.runsLog), ['broken']);
          expect(harness.bootFailuresFile.readAsStringSync().trim(), '1');
          expect(Directory(harness.prevEmbedderDir).existsSync(), isTrue);
          expect(
            harness.readLines(harness.busctlLog),
            isNot(contains(_kSwitchToDesktopArgs)),
          );

          // Second fast crash: triggers rollback from .prev and relaunches once.
          final second = await harness.run();
          expect(second.exitCode, 0, reason: '${second.stderr}');
          expect('${second.stderr}', contains('rolled back'));
          expect(harness.readLines(harness.runsLog), [
            'broken',
            'broken',
            'healthy',
          ]);
          expect(Directory(harness.prevEmbedderDir).existsSync(), isFalse);
          expect(Directory(harness.failedEmbedderDir).existsSync(), isTrue);
          expect(
            File(
              p.join(harness.embedderDir, 'switch_launcher_embedder'),
            ).readAsStringSync(),
            contains('healthy'),
          );
          expect(
            File(
              p.join(harness.failedEmbedderDir, 'switch_launcher_embedder'),
            ).readAsStringSync(),
            contains('broken'),
          );
          expect(harness.updatePendingFile.existsSync(), isFalse);
          expect(harness.bootFailuresFile.existsSync(), isFalse);

          final busctlCalls = harness.readLines(harness.busctlLog);
          expect(busctlCalls, contains(_kInterceptModeArgs));
          expect(busctlCalls, isNot(contains(_kSwitchToDesktopArgs)));
        },
      );

      test(
        '3 fast crashes without .prev trigger SwitchToDesktopMode fallback',
        () async {
          await harness.writeEmbedder(
            'printf "crash\\n" >> "${harness.runsLog.path}"\nexit 1',
          );

          final run1 = await harness.run();
          expect(run1.exitCode, 1);
          expect(harness.bootFailuresFile.readAsStringSync().trim(), '1');
          expect(
            harness.readLines(harness.busctlLog),
            isNot(contains(_kSwitchToDesktopArgs)),
          );

          final run2 = await harness.run();
          expect(run2.exitCode, 1);
          expect(harness.bootFailuresFile.readAsStringSync().trim(), '2');
          expect(
            harness.readLines(harness.busctlLog),
            isNot(contains(_kSwitchToDesktopArgs)),
          );

          final run3 = await harness.run();
          expect(run3.exitCode, 1);
          expect(harness.bootFailuresFile.existsSync(), isFalse);

          final busctlCalls = harness.readLines(harness.busctlLog);
          expect(busctlCalls, contains(_kInterceptModeArgs));
          expect(busctlCalls, contains(_kSwitchToDesktopArgs));
        },
      );

      test(
        'exit 143 (SIGTERM) does not increment boot_failures or roll back',
        () async {
          await harness.writeEmbedder(
            'printf "sigterm\\n" >> "${harness.runsLog.path}"\nexit 143',
          );
          await harness.writeEmbedder('exit 0', prev: true);
          await harness.updatePendingFile.writeAsString('0.2.0\n');

          final run1 = await harness.run();
          final run2 = await harness.run();

          expect(run1.exitCode, 143);
          expect(run2.exitCode, 143);
          expect(harness.bootFailuresFile.existsSync(), isFalse);
          expect(harness.updatePendingFile.existsSync(), isTrue);
          expect(Directory(harness.prevEmbedderDir).existsSync(), isTrue);
          expect(Directory(harness.failedEmbedderDir).existsSync(), isFalse);

          final busctlCalls = harness.readLines(harness.busctlLog);
          expect(busctlCalls, contains(_kInterceptModeArgs));
          expect(busctlCalls, isNot(contains(_kSwitchToDesktopArgs)));
        },
      );

      test('crash after fresh boot_ok does not count as boot failure', () async {
        await harness.bootOkFile.writeAsString('2026-01-01T00:00:00Z\n');
        await harness.writeEmbedder(
          'printf "2026-12-25T10:00:00Z\\n" > "${harness.bootOkFile.path}.part"\n'
          'mv "${harness.bootOkFile.path}.part" "${harness.bootOkFile.path}"\n'
          'exit 1',
        );
        await harness.writeEmbedder('exit 0', prev: true);
        await harness.updatePendingFile.writeAsString('0.2.0\n');

        final result = await harness.run();
        expect(result.exitCode, 1);
        expect(harness.bootFailuresFile.existsSync(), isFalse);
        expect(Directory(harness.prevEmbedderDir).existsSync(), isTrue);
        expect(
          harness.readLines(harness.busctlLog),
          isNot(contains(_kSwitchToDesktopArgs)),
        );
      });
    },
  );
}
