import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/diagnostics/application/linux_rescue.dart';
import 'package:switch_launcher/src/features/diagnostics/application/rescue_port.dart';

void main() {
  group('UnsupportedRescue', () {
    test(
      'reports unsupported and throws RescueException on every action',
      () async {
        const rescue = UnsupportedRescue();
        expect(rescue.isSupported, isFalse);
        await expectLater(
          rescue.resetController(),
          throwsA(isA<RescueException>()),
        );
        await expectLater(
          rescue.forceStopSteam(),
          throwsA(isA<RescueException>()),
        );
        await expectLater(
          rescue.exportConfigBackup(),
          throwsA(isA<RescueException>()),
        );
      },
    );
  });

  group('LinuxRescue', () {
    late Directory tempRoot;
    late Directory configDir;
    late Directory stateDir;
    late Directory backupRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('rescue_test_');
      configDir = await Directory(p.join(tempRoot.path, 'config')).create();
      stateDir = await Directory(p.join(tempRoot.path, 'state')).create();
      backupRoot = Directory(p.join(tempRoot.path, 'backups'));
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('resetController delegates to callback and wraps failures', () async {
      var resetCalls = 0;
      final okRescue = LinuxRescue(
        configDir: configDir.path,
        stateDir: stateDir.path,
        onResetController: () async => resetCalls++,
      );
      expect(okRescue.isSupported, isTrue);
      await okRescue.resetController();
      expect(resetCalls, 1);

      final missingCallback = LinuxRescue(
        configDir: configDir.path,
        stateDir: stateDir.path,
      );
      await expectLater(
        missingCallback.resetController(),
        throwsA(
          isA<RescueException>().having(
            (e) => e.message,
            'message',
            'Controller reset is not available',
          ),
        ),
      );

      final failingCallback = LinuxRescue(
        configDir: configDir.path,
        stateDir: stateDir.path,
        onResetController: () async => throw StateError('dbus offline'),
      );
      await expectLater(
        failingCallback.resetController(),
        throwsA(
          isA<RescueException>().having(
            (e) => e.message,
            'message',
            contains('dbus offline'),
          ),
        ),
      );
    });

    test(
      'forceStopSteam invokes pkill with fixed argv and handles exit codes',
      () async {
        final invocations = <(String, List<String>)>[];
        var exitCode = 0;
        var stderr = '';
        var throwProcess = false;

        final rescue = LinuxRescue(
          configDir: configDir.path,
          stateDir: stateDir.path,
          runner: (exe, args) async {
            invocations.add((exe, args));
            if (throwProcess) {
              throw const ProcessException('pkill', [
                '-TERM',
                '-x',
                'steam',
              ], 'not found');
            }
            return ProcessResult(0, exitCode, '', stderr);
          },
        );

        // Exit 0 -> Steam was running and signalled.
        expect(await rescue.forceStopSteam(), isTrue);
        expect(invocations.single, ('pkill', const ['-TERM', '-x', 'steam']));

        // Exit 1 -> Steam was not running (clean false, not an error).
        exitCode = 1;
        expect(await rescue.forceStopSteam(), isFalse);

        // Exit 2 -> RescueException.
        exitCode = 2;
        stderr = 'syntax error';
        await expectLater(
          rescue.forceStopSteam(),
          throwsA(
            isA<RescueException>().having(
              (e) => e.message,
              'message',
              'syntax error',
            ),
          ),
        );

        // ProcessException -> RescueException.
        throwProcess = true;
        await expectLater(
          rescue.forceStopSteam(),
          throwsA(isA<RescueException>()),
        );
      },
    );

    test(
      'exportConfigBackup copies only allow-listed files and excludes artwork cache',
      () async {
        await File(
          p.join(configDir.path, 'config.toml'),
        ).writeAsString('[settings]\nuser_name = "Player"\n');
        await File(p.join(configDir.path, 'extra.txt')).writeAsString('ignore');

        // Populate subset of state files + artwork cache that must NOT be copied.
        await File(p.join(stateDir.path, 'history.json')).writeAsString('[]');
        await File(p.join(stateDir.path, 'play_time.json')).writeAsString('{}');
        await File(
          p.join(stateDir.path, 'energy_log.json'),
        ).writeAsString('{}');
        await File(
          p.join(stateDir.path, 'perf_profiles.json'),
        ).writeAsString('{}');
        await File(
          p.join(stateDir.path, 'controller_profiles.json'),
        ).writeAsString('{}');
        await File(
          p.join(stateDir.path, 'pad_sensors.json'),
        ).writeAsString('{}');
        await File(
          p.join(stateDir.path, 'quick_levels.json'),
        ).writeAsString('{}');
        await File(p.join(stateDir.path, 'index.json')).writeAsString('{}');
        final artworkDir = await Directory(
          p.join(stateDir.path, 'artwork'),
        ).create();
        await File(
          p.join(artworkDir.path, 'cover.png'),
        ).writeAsBytes([1, 2, 3]);
        await File(p.join(stateDir.path, 'launcher.log')).writeAsString('log');

        final rescue = LinuxRescue(
          configDir: configDir.path,
          stateDir: stateDir.path,
          backupRoot: backupRoot.path,
          clock: () => DateTime(2026, 12, 25, 10, 30, 45),
        );

        final result = await rescue.exportConfigBackup();
        expect(
          result,
          const BackupResult(
            directoryName: 'backup-20261225-103045',
            fileCount: 9,
          ),
        );

        final createdDir = Directory(
          p.join(backupRoot.path, result.directoryName),
        );
        expect(await createdDir.exists(), isTrue);

        final copiedNames = await createdDir
            .list()
            .map((e) => p.basename(e.path))
            .toSet();
        expect(copiedNames, {
          'config.toml',
          'history.json',
          'play_time.json',
          'energy_log.json',
          'perf_profiles.json',
          'controller_profiles.json',
          'pad_sensors.json',
          'quick_levels.json',
          'index.json',
        });
        expect(copiedNames, isNot(contains('artwork')));
        expect(copiedNames, isNot(contains('launcher.log')));
        expect(copiedNames, isNot(contains('extra.txt')));
        expect(
          await File(p.join(createdDir.path, 'config.toml')).readAsString(),
          '[settings]\nuser_name = "Player"\n',
        );
      },
    );

    test(
      'exportConfigBackup handles partially missing files cleanly',
      () async {
        await File(
          p.join(stateDir.path, 'history.json'),
        ).writeAsString('["a"]');
        final rescue = LinuxRescue(
          configDir: configDir.path,
          stateDir: stateDir.path,
          backupRoot: backupRoot.path,
          clock: () => DateTime(2026, 1, 2, 3, 4, 5),
        );

        final result = await rescue.exportConfigBackup();
        expect(
          result,
          const BackupResult(
            directoryName: 'backup-20260102-030405',
            fileCount: 1,
          ),
        );
      },
    );
  });
}
