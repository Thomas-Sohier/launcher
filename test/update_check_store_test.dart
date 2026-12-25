import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/update/application/update_check_store.dart';

void main() {
  group('UpdateCheckState', () {
    test('isDue returns true when never checked', () {
      expect(
        UpdateCheckState.empty.isDue(
          DateTime.utc(2026, 12, 25, 10),
          UpdateCheckState.defaultInterval,
        ),
        isTrue,
      );
    });

    test('isDue compares elapsed time against 24h interval', () {
      final checkedAt = DateTime.utc(2026, 12, 24, 10);
      final state = UpdateCheckState(lastCheckedAt: checkedAt);
      const interval = Duration(hours: 24);

      expect(
        state.isDue(
          checkedAt.add(const Duration(hours: 23, minutes: 59, seconds: 59)),
          interval,
        ),
        isFalse,
      );
      expect(
        state.isDue(checkedAt.add(const Duration(hours: 24)), interval),
        isTrue,
      );
      expect(
        state.isDue(checkedAt.add(const Duration(hours: 25)), interval),
        isTrue,
      );
    });

    test('implements value equality and hashCode', () {
      final at = DateTime.utc(2026, 12, 25, 12);
      final a = UpdateCheckState(
        lastCheckedAt: at,
        availableVersion: '1.2.0',
        availableTag: 'v1.2.0',
      );
      final b = UpdateCheckState(
        lastCheckedAt: at,
        availableVersion: '1.2.0',
        availableTag: 'v1.2.0',
      );
      final c = UpdateCheckState(
        lastCheckedAt: at,
        availableVersion: '1.3.0',
        availableTag: 'v1.3.0',
      );

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });

  group('MemoryUpdateCheckStore', () {
    test('loads and saves in memory', () async {
      final store = MemoryUpdateCheckStore();
      expect(await store.load(), UpdateCheckState.empty);

      final next = UpdateCheckState(
        lastCheckedAt: DateTime.utc(2026, 12, 25, 8),
        availableVersion: '0.9.0',
        availableTag: 'v0.9.0',
      );
      await store.save(next);
      expect(await store.load(), next);
    });
  });

  group('FileUpdateCheckStore', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('update_check_store_');
      addTearDown(() => dir.deleteSync(recursive: true));
    });

    test('resolves path under stateDir, XDG_STATE_HOME, or HOME', () {
      expect(
        FileUpdateCheckStore(stateDir: '/custom/state').path,
        p.join('/custom/state', 'update_check.json'),
      );
      expect(
        FileUpdateCheckStore(
          environment: const {'XDG_STATE_HOME': '/xdg'},
        ).path,
        p.join('/xdg', 'switch-launcher', 'update_check.json'),
      );
      expect(
        FileUpdateCheckStore(environment: const {'HOME': '/home/kiosk'}).path,
        p.join(
          '/home/kiosk',
          '.local',
          'state',
          'switch-launcher',
          'update_check.json',
        ),
      );
    });

    test(
      'round-trips JSON cleanly and leaves no temporary .part file',
      () async {
        final store = FileUpdateCheckStore(stateDir: dir.path);
        expect(await store.load(), UpdateCheckState.empty);

        final withUpdate = UpdateCheckState(
          lastCheckedAt: DateTime.utc(2026, 12, 25, 10, 30, 15),
          availableVersion: '2.1.0',
          availableTag: 'v2.1.0',
        );
        await store.save(withUpdate);
        expect(await store.load(), withUpdate);
        expect(File('${store.path}.part').existsSync(), isFalse);

        final upToDate = UpdateCheckState(
          lastCheckedAt: DateTime.utc(2026, 12, 26, 10, 30, 15),
        );
        await store.save(upToDate);
        expect(await store.load(), upToDate);
      },
    );

    test(
      'returns empty state on missing, corrupted, or malformed files',
      () async {
        final store = FileUpdateCheckStore(stateDir: dir.path);
        expect(await store.load(), UpdateCheckState.empty);

        for (final content in ['{not json', '[]', '""', '42', '']) {
          File(store.path).writeAsStringSync(content);
          expect(await store.load(), UpdateCheckState.empty, reason: content);
        }

        File(store.path).writeAsBytesSync([0xff, 0xfe]);
        expect(await store.load(), UpdateCheckState.empty);

        File(store.path).writeAsStringSync(
          '{"lastCheckedAt":"not-a-date","availableVersion":123,"availableTag":""}',
        );
        expect(await store.load(), UpdateCheckState.empty);
      },
    );
  });
}
