import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/build_embedder.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('build_embedder_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('needsCmakeConfigure', () {
    const expected = <String, String>{
      'CMAKE_BUILD_TYPE': 'Release',
      'FLUTTER_ENGINE_DIR': '/opt/flutter/engine/release',
    };

    test('returns true when build directory does not exist', () {
      final missingDir = p.join(tempDir.path, 'missing');
      expect(needsCmakeConfigure(missingDir, expected), isTrue);
    });

    test('returns true when build.ninja is missing', () {
      final buildDir = Directory(p.join(tempDir.path, 'no_ninja'))
        ..createSync();
      File(p.join(buildDir.path, 'CMakeCache.txt')).writeAsStringSync('''
CMAKE_BUILD_TYPE:STRING=Release
FLUTTER_ENGINE_DIR:PATH=/opt/flutter/engine/release
''');
      expect(needsCmakeConfigure(buildDir.path, expected), isTrue);
    });

    test('returns true when CMakeCache.txt is missing', () {
      final buildDir = Directory(p.join(tempDir.path, 'no_cache'))
        ..createSync();
      File(p.join(buildDir.path, 'build.ninja')).writeAsStringSync('# ninja\n');
      expect(needsCmakeConfigure(buildDir.path, expected), isTrue);
    });

    test('returns false when build.ninja and CMakeCache.txt match', () {
      final buildDir = Directory(p.join(tempDir.path, 'matching'))
        ..createSync();
      File(p.join(buildDir.path, 'build.ninja')).writeAsStringSync('# ninja\n');
      File(p.join(buildDir.path, 'CMakeCache.txt')).writeAsStringSync('''
# This is the CMakeCache file.
// Choose the type of build.
CMAKE_BUILD_TYPE:STRING=Release

// Path to Flutter engine artifacts
FLUTTER_ENGINE_DIR:PATH=/opt/flutter/engine/release
CMAKE_CXX_FLAGS:STRING=-DFOO=bar
''');
      expect(needsCmakeConfigure(buildDir.path, expected), isFalse);
    });

    test('returns true when FLUTTER_ENGINE_DIR mismatches', () {
      final buildDir = Directory(p.join(tempDir.path, 'wrong_engine'))
        ..createSync();
      File(p.join(buildDir.path, 'build.ninja')).writeAsStringSync('# ninja\n');
      File(p.join(buildDir.path, 'CMakeCache.txt')).writeAsStringSync('''
CMAKE_BUILD_TYPE:STRING=Release
FLUTTER_ENGINE_DIR:PATH=/opt/flutter/engine/debug
''');
      expect(needsCmakeConfigure(buildDir.path, expected), isTrue);
    });

    test('returns true when CMAKE_BUILD_TYPE mismatches', () {
      final buildDir = Directory(p.join(tempDir.path, 'wrong_type'))
        ..createSync();
      File(p.join(buildDir.path, 'build.ninja')).writeAsStringSync('# ninja\n');
      File(p.join(buildDir.path, 'CMakeCache.txt')).writeAsStringSync('''
CMAKE_BUILD_TYPE:STRING=Debug
FLUTTER_ENGINE_DIR:PATH=/opt/flutter/engine/release
''');
      expect(needsCmakeConfigure(buildDir.path, expected), isTrue);
    });

    test('returns true when an expected key is absent', () {
      final buildDir = Directory(p.join(tempDir.path, 'missing_key'))
        ..createSync();
      File(p.join(buildDir.path, 'build.ninja')).writeAsStringSync('# ninja\n');
      File(p.join(buildDir.path, 'CMakeCache.txt')).writeAsStringSync('''
CMAKE_BUILD_TYPE:STRING=Release
''');
      expect(needsCmakeConfigure(buildDir.path, expected), isTrue);
    });
  });

  group('copyFileIfChanged', () {
    test('creates missing destination and parent directories', () {
      final source = File(p.join(tempDir.path, 'src.txt'))
        ..writeAsStringSync('hello');
      final fixedTime = DateTime.utc(2025, 6, 1, 12);
      source.setLastModifiedSync(fixedTime);

      final dest = File(p.join(tempDir.path, 'nested', 'dir', 'dst.txt'));
      expect(copyFileIfChanged(source, dest), isTrue);
      expect(dest.existsSync(), isTrue);
      expect(dest.readAsStringSync(), 'hello');
      expect(
        dest.lastModifiedSync().isAtSameMomentAs(source.lastModifiedSync()),
        isTrue,
      );
    });

    test('skips identical file without modifying destination', () {
      final source = File(p.join(tempDir.path, 'src.txt'))
        ..writeAsStringSync('hello');
      final fixedTime = DateTime.utc(2025, 6, 1, 12);
      source.setLastModifiedSync(fixedTime);

      final dest = File(p.join(tempDir.path, 'dst.txt'));
      expect(copyFileIfChanged(source, dest), isTrue);

      // Same length and mtime sentinel proves copyFileIfChanged skips I/O.
      dest
        ..writeAsStringSync('XXXXX')
        ..setLastModifiedSync(source.lastModifiedSync());

      expect(copyFileIfChanged(source, dest), isFalse);
      expect(dest.readAsStringSync(), 'XXXXX');
      expect(
        dest.lastModifiedSync().isAtSameMomentAs(source.lastModifiedSync()),
        isTrue,
      );
    });

    test('overwrites when size changes', () {
      final source = File(p.join(tempDir.path, 'src.txt'))
        ..writeAsStringSync('hello');
      final fixedTime = DateTime.utc(2025, 6, 1, 12);
      source.setLastModifiedSync(fixedTime);

      final dest = File(p.join(tempDir.path, 'dst.txt'));
      expect(copyFileIfChanged(source, dest), isTrue);

      source
        ..writeAsStringSync('hello world')
        ..setLastModifiedSync(fixedTime);

      expect(copyFileIfChanged(source, dest), isTrue);
      expect(dest.readAsStringSync(), 'hello world');
    });

    test('overwrites when mtime changes', () {
      final source = File(p.join(tempDir.path, 'src.txt'))
        ..writeAsStringSync('hello');
      final firstTime = DateTime.utc(2025, 6, 1, 12);
      final secondTime = DateTime.utc(2025, 6, 1, 12, 0, 5);
      source.setLastModifiedSync(firstTime);

      final dest = File(p.join(tempDir.path, 'dst.txt'));
      expect(copyFileIfChanged(source, dest), isTrue);

      source
        ..writeAsStringSync('world')
        ..setLastModifiedSync(secondTime);

      expect(copyFileIfChanged(source, dest), isTrue);
      expect(dest.readAsStringSync(), 'world');
      expect(
        dest.lastModifiedSync().isAtSameMomentAs(source.lastModifiedSync()),
        isTrue,
      );
    });
  });

  group('syncDirectory', () {
    test(
      'copies new files, skips unchanged, updates changed, and prunes stale',
      () {
        final src = Directory(p.join(tempDir.path, 'src'))..createSync();
        final dst = Directory(p.join(tempDir.path, 'dst'));

        final t1 = DateTime.utc(2025, 6, 1, 10);
        final t2 = DateTime.utc(2025, 6, 1, 11);

        final keepFile = File(p.join(src.path, 'keep.txt'))
          ..writeAsStringSync('same')
          ..setLastModifiedSync(t1);
        final updateFile = File(p.join(src.path, 'sub', 'update.txt'))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('v1')
          ..setLastModifiedSync(t1);
        final removedLater = File(p.join(src.path, 'old', 'nested', 'gone.txt'))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('bye')
          ..setLastModifiedSync(t1);

        syncDirectory(src, dst);

        final dstKeep = File(p.join(dst.path, 'keep.txt'));
        final dstUpdate = File(p.join(dst.path, 'sub', 'update.txt'));
        final dstGone = File(p.join(dst.path, 'old', 'nested', 'gone.txt'));
        expect(dstKeep.readAsStringSync(), 'same');
        expect(dstUpdate.readAsStringSync(), 'v1');
        expect(dstGone.readAsStringSync(), 'bye');

        // Mark dstKeep with same length + mtime to verify it is skipped.
        dstKeep
          ..writeAsStringSync('MARK')
          ..setLastModifiedSync(keepFile.lastModifiedSync());

        // Update one file, add a new file, delete old subtree from source.
        updateFile
          ..writeAsStringSync('v2-updated')
          ..setLastModifiedSync(t2);
        File(p.join(src.path, 'added.txt'))
          ..writeAsStringSync('new')
          ..setLastModifiedSync(t2);
        Directory(p.join(src.path, 'old')).deleteSync(recursive: true);
        expect(removedLater.existsSync(), isFalse);

        // Add an extra stale empty dir and stale file directly in dst.
        Directory(
          p.join(dst.path, 'stale_empty', 'deep'),
        ).createSync(recursive: true);
        File(p.join(dst.path, 'stale.txt')).writeAsStringSync('stale');

        syncDirectory(src, dst);

        expect(dstKeep.readAsStringSync(), 'MARK');
        expect(dstUpdate.readAsStringSync(), 'v2-updated');
        expect(File(p.join(dst.path, 'added.txt')).readAsStringSync(), 'new');
        expect(dstGone.existsSync(), isFalse);
        expect(Directory(p.join(dst.path, 'old')).existsSync(), isFalse);
        expect(
          Directory(p.join(dst.path, 'stale_empty')).existsSync(),
          isFalse,
        );
        expect(File(p.join(dst.path, 'stale.txt')).existsSync(), isFalse);
      },
    );
  });
}
