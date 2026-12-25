import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/shared/storage/json_state_store.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

void main() {
  FileJsonStateStore<Map<String, int>> makeStore({
    String? path,
    Map<String, String>? environment,
    Logger? logger,
    String? label,
  }) => FileJsonStateStore<Map<String, int>>(
    fileName: 'sample.json',
    path: path,
    environment: environment,
    fallback: const {},
    decode: (raw) {
      if (raw is! Map) throw const FormatException('not an object');
      return {
        for (final MapEntry(:key, :value) in raw.entries)
          if (key is String && value is int) key: value,
      };
    },
    encode: (value) => value,
    logger: logger,
    label: label,
  );

  group('FileJsonStateStore', () {
    test('resolves path from XDG_STATE_HOME or HOME', () {
      expect(
        makeStore(environment: {'XDG_STATE_HOME': '/state'}).path,
        p.join('/state', 'switch-launcher', 'sample.json'),
      );
      expect(
        makeStore(environment: {'HOME': '/home/player'}).path,
        p.join(
          '/home/player',
          '.local',
          'state',
          'switch-launcher',
          'sample.json',
        ),
      );
    });

    test('returns fallback on missing file', () async {
      final dir = await Directory.systemTemp.createTemp('json_state_missing_');
      addTearDown(() => dir.delete(recursive: true));
      final store = makeStore(path: p.join(dir.path, 'missing.json'));

      expect(await store.read(), isEmpty);
    });

    test(
      'writes atomically and round-trips JSON without leftover .part',
      () async {
        final dir = await Directory.systemTemp.createTemp('json_state_write_');
        addTearDown(() => dir.delete(recursive: true));
        final path = p.join(dir.path, 'nested', 'sample.json');
        final store = makeStore(path: path);

        await store.write({'a': 1, 'b': 2});

        expect(await store.read(), {'a': 1, 'b': 2});
        expect(File('$path.part').existsSync(), isFalse);
      },
    );

    test(
      'returns fallback and logs warning on corrupt JSON or decode FormatException',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'json_state_corrupt_',
        );
        addTearDown(() => dir.delete(recursive: true));
        final path = p.join(dir.path, 'sample.json');
        final logger = Logger(
          'test_json_state_${DateTime.now().microsecondsSinceEpoch}',
        );
        final records = <LogRecord>[];
        final sub = logger.onRecord.listen(records.add);
        addTearDown(sub.cancel);

        final store = makeStore(path: path, logger: logger, label: 'sample');

        await File(path).writeAsString('{broken');
        expect(await store.read(), isEmpty);
        expect(records, hasLength(1));
        expect(records.single.message, 'sample unreadable ($path)');

        records.clear();
        await File(path).writeAsString('[1, 2, 3]');
        expect(await store.read(), isEmpty);
        expect(records, hasLength(1));
        expect(records.single.message, 'sample unreadable ($path)');
        expect(records.single.error, isA<FormatException>());
      },
    );

    test(
      'wraps FileSystemException in StoreException on write failure',
      () async {
        final dir = await Directory.systemTemp.createTemp('json_state_err_');
        addTearDown(() => dir.delete(recursive: true));
        final blocker = p.join(dir.path, 'taken');
        await File(blocker).writeAsString('not a dir');
        final store = makeStore(path: p.join(blocker, 'sample.json'));

        expect(() => store.write({'a': 1}), throwsA(isA<StoreException>()));
      },
    );
  });

  test('MemoryJsonStateStore keeps latest value in memory', () async {
    final store = MemoryJsonStateStore<int>(1);
    expect(await store.read(), 1);
    await store.write(42);
    expect(await store.read(), 42);
  });
}
