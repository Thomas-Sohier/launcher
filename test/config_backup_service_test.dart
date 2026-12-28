import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/system/application/config_backup_service.dart';

void main() {
  late Directory tempRoot;
  late Directory configDir;
  late Directory stateDir;
  late Directory restoreConfigDir;
  late Directory restoreStateDir;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('config_backup_test_');
    configDir = Directory(p.join(tempRoot.path, 'config'));
    stateDir = Directory(p.join(tempRoot.path, 'state'));
    restoreConfigDir = Directory(p.join(tempRoot.path, 'restore_config'));
    restoreStateDir = Directory(p.join(tempRoot.path, 'restore_state'));
    await configDir.create(recursive: true);
    await stateDir.create(recursive: true);
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test(
    'round-trips allow-listed files via JSON and file export/import',
    () async {
      await File(
        p.join(configDir.path, 'config.toml'),
      ).writeAsString('[ui]\nlanguage = "fr"\n');
      await File(
        p.join(stateDir.path, 'perf_profiles.json'),
      ).writeAsString('{"global":{"tdp":15}}');
      await File(
        p.join(stateDir.path, 'quick_levels.json'),
      ).writeAsString('{"volume":0.5}');
      // Non-allowlisted file must NOT be exported.
      await File(
        p.join(stateDir.path, 'artwork_cache.bin'),
      ).writeAsString('NO');

      final fixedTime = DateTime.utc(2026, 12, 28, 12, 30);
      final exporter = ConfigBackupService(
        configDir: configDir.path,
        stateDir: stateDir.path,
        clock: () => fixedTime,
      );

      final archivePath = p.join(tempRoot.path, 'backup.json');
      final exported = await exporter.exportToFile(archivePath);
      expect(exported.fileCount, 3);
      expect(exported.exportedAt, fixedTime);

      final decoded =
          jsonDecode(await File(archivePath).readAsString())
              as Map<String, Object?>;
      expect(decoded['schemaVersion'], 1);
      expect((decoded['state'] as Map<String, Object?>).keys, {
        'perf_profiles.json',
        'quick_levels.json',
      });

      final importer = ConfigBackupService(
        configDir: restoreConfigDir.path,
        stateDir: restoreStateDir.path,
        clock: () => fixedTime,
      );
      final imported = await importer.importFromFile(archivePath);
      expect(imported.fileCount, 3);
      expect(
        await File(p.join(restoreConfigDir.path, 'config.toml')).readAsString(),
        '[ui]\nlanguage = "fr"\n',
      );
      expect(
        await File(
          p.join(restoreStateDir.path, 'perf_profiles.json'),
        ).readAsString(),
        '{"global":{"tdp":15}}',
      );
      expect(
        await File(
          p.join(restoreStateDir.path, 'quick_levels.json'),
        ).readAsString(),
        '{"volume":0.5}',
      );
      expect(
        await File(p.join(restoreStateDir.path, 'artwork_cache.bin')).exists(),
        isFalse,
      );
    },
  );

  test('exports cleanly when optional files are missing', () async {
    final service = ConfigBackupService(
      configDir: configDir.path,
      stateDir: stateDir.path,
      clock: () => DateTime.utc(2026),
    );
    final json = await service.exportToJson();
    final summary = await service.importFromJson(json);
    expect(summary.fileCount, 0);
  });

  test(
    'rejects invalid JSON, wrong schemaVersion, unknown files, and traversal',
    () async {
      final service = ConfigBackupService(
        configDir: restoreConfigDir.path,
        stateDir: restoreStateDir.path,
      );

      await expectLater(
        service.importFromJson('{not json'),
        throwsA(isA<ConfigBackupException>()),
      );
      await expectLater(
        service.importFromJson(jsonEncode({'schemaVersion': 2})),
        throwsA(isA<ConfigBackupException>()),
      );
      await expectLater(
        service.importFromJson(
          jsonEncode({
            'schemaVersion': 1,
            'config': {'../evil.toml': 'boom'},
          }),
        ),
        throwsA(isA<ConfigBackupException>()),
      );
      await expectLater(
        service.importFromJson(
          jsonEncode({
            'schemaVersion': 1,
            'state': {'unknown.json': '{}'},
          }),
        ),
        throwsA(isA<ConfigBackupException>()),
      );
      // All-or-nothing: valid config entry alongside invalid state entry must write nothing.
      await expectLater(
        service.importFromJson(
          jsonEncode({
            'schemaVersion': 1,
            'config': {'config.toml': 'should-not-write'},
            'state': {'../escape.json': '{}'},
          }),
        ),
        throwsA(isA<ConfigBackupException>()),
      );
      expect(
        await File(p.join(restoreConfigDir.path, 'config.toml')).exists(),
        isFalse,
      );
    },
  );
}
