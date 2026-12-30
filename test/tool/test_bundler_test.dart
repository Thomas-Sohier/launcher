import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/check/test_bundler.dart';

const _simpleUnitTest = '''
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('adds', () => expect(1 + 1, 2));
}
''';

const _widgetTestWithView = '''
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('resizes view', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.reset);
  });
}
''';

void main() {
  group('isBundleable', () {
    test('accepts standard unit and widget tests', () {
      expect(isBundleable('test/foo_test.dart', _simpleUnitTest), isTrue);
      expect(isBundleable('test/bar_test.dart', _widgetTestWithView), isTrue);
      expect(
        isBundleable(
          'test/tool/baz_test.dart',
          'void main() => test("a", () {});',
        ),
        isTrue,
      );
    });

    test('rejects screenshot_test.dart', () {
      expect(
        isBundleable('test/screenshot_test.dart', _simpleUnitTest),
        isFalse,
      );
    });

    test('rejects file-level test annotations', () {
      for (final annotation in [
        '@TestOn("linux")',
        '@Timeout(Duration(seconds: 60))',
        '@Tags(["slow"])',
        '@Skip("broken")',
      ]) {
        expect(
          isBundleable(
            'test/annotated_test.dart',
            '$annotation\n$_simpleUnitTest',
          ),
          isFalse,
          reason: annotation,
        );
      }
    });

    test('rejects library and part directives', () {
      expect(
        isBundleable('test/lib_test.dart', 'library foo;\n$_simpleUnitTest'),
        isFalse,
      );
      expect(
        isBundleable(
          'test/part_test.dart',
          "part 'helper.dart';\n$_simpleUnitTest",
        ),
        isFalse,
      );
    });

    test('rejects setUpAll and tearDownAll', () {
      expect(
        isBundleable(
          'test/setup_all_test.dart',
          'void main() { setUpAll(() {}); test("a", () {}); }',
        ),
        isFalse,
      );
      expect(
        isBundleable(
          'test/teardown_all_test.dart',
          'void main() { tearDownAll(() {}); test("a", () {}); }',
        ),
        isFalse,
      );
    });

    test('rejects non-standard or async main signatures', () {
      expect(
        isBundleable(
          'test/args_test.dart',
          'void main(List<String> args) { test("a", () {}); }',
        ),
        isFalse,
      );
      expect(
        isBundleable(
          'test/async_main_test.dart',
          'Future<void> main() async { test("a", () {}); }',
        ),
        isFalse,
      );
    });

    test('rejects custom Flutter bindings and global overrides', () {
      expect(
        isBundleable(
          'test/binding_test.dart',
          'class _B extends AutomatedTestWidgetsFlutterBinding {}\n$_simpleUnitTest',
        ),
        isFalse,
      );
      expect(
        isBundleable(
          'test/io_test.dart',
          'void main() { IOOverrides.global = null; }',
        ),
        isFalse,
      );
      expect(
        isBundleable(
          'test/hook_test.dart',
          'void main() { createNetworkPort = () => fake; }',
        ),
        isFalse,
      );
      expect(
        isBundleable(
          'test/watch_test.dart',
          'void main() { ConfigLoader.watchDirectory = (_) => const Stream.empty(); }',
        ),
        isFalse,
      );
      expect(
        isBundleable(
          'test/logger_test.dart',
          'void main() { Logger.root.level = Level.ALL; }',
        ),
        isFalse,
      );
      expect(
        isBundleable(
          'test/http_test.dart',
          'void main() { final client = HttpClient(); }',
        ),
        isFalse,
      );
    });
  });

  group('generateTestBundles', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('test_bundler_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    String writeTest(String relPath, String content) {
      final file = File(p.join(tempDir.path, relPath));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
      return relPath;
    }

    test(
      'generates balanced round-robin bundles with valid relative imports',
      () {
        final files = [
          writeTest('test/a_test.dart', _simpleUnitTest),
          writeTest('test/b_test.dart', _simpleUnitTest),
          writeTest('test/c_test.dart', _simpleUnitTest),
          writeTest('test/tool/d_test.dart', _simpleUnitTest),
          writeTest('test/e_test.dart', _simpleUnitTest),
          writeTest('test/screenshot_test.dart', _simpleUnitTest),
        ];

        final plan = generateTestBundles(
          testFiles: files,
          root: tempDir.path,
          shardCount: 2,
        );

        expect(plan.bundledCount, 5);
        expect(plan.isolatedFiles, ['test/screenshot_test.dart']);
        expect(plan.bundleFiles, [
          '.dart_tool/check_bundles/bundle_0_test.dart',
          '.dart_tool/check_bundles/bundle_1_test.dart',
        ]);
        expect(plan.allTargets, [...plan.bundleFiles, ...plan.isolatedFiles]);

        final bundle0 = File(
          p.join(tempDir.path, plan.bundleFiles[0]),
        ).readAsStringSync();
        final bundle1 = File(
          p.join(tempDir.path, plan.bundleFiles[1]),
        ).readAsStringSync();

        // Round-robin: 0 -> a, c, e; 1 -> b, tool/d.
        expect(bundle0, contains("import '../../test/a_test.dart' as t0;"));
        expect(bundle0, contains("import '../../test/c_test.dart' as t1;"));
        expect(bundle0, contains("import '../../test/e_test.dart' as t2;"));
        expect(bundle0, contains("group('test/a_test.dart', t0.main);"));
        expect(bundle0, contains("group('test/c_test.dart', t1.main);"));
        expect(bundle0, contains("group('test/e_test.dart', t2.main);"));

        expect(bundle1, contains("import '../../test/b_test.dart' as t0;"));
        expect(
          bundle1,
          contains("import '../../test/tool/d_test.dart' as t1;"),
        );
        expect(bundle1, contains("group('test/b_test.dart', t0.main);"));
        expect(bundle1, contains("group('test/tool/d_test.dart', t1.main);"));
      },
    );

    test('wraps bundles in test/flutter_test_config.dart when present', () {
      writeTest(
        'test/flutter_test_config.dart',
        'Future<void> testExecutable(f) async {}',
      );
      final files = [
        writeTest('test/a_test.dart', _simpleUnitTest),
        writeTest('test/b_test.dart', _simpleUnitTest),
        writeTest('test/c_test.dart', _simpleUnitTest),
      ];

      final plan = generateTestBundles(
        testFiles: files,
        root: tempDir.path,
        shardCount: 2,
      );

      final bundle0 = File(
        p.join(tempDir.path, plan.bundleFiles[0]),
      ).readAsStringSync();
      expect(
        bundle0,
        contains("import '../../test/flutter_test_config.dart' as config;"),
      );
      expect(
        bundle0,
        contains('Future<void> main() => config.testExecutable(() {'),
      );
    });

    test('cleans up stale bundle files before writing', () {
      final outDir = Directory(
        p.join(tempDir.path, '.dart_tool', 'check_bundles'),
      )..createSync(recursive: true);
      final stale = File(p.join(outDir.path, 'bundle_99_test.dart'))
        ..writeAsStringSync('// stale');
      final unrelated = File(p.join(outDir.path, 'notes.txt'))
        ..writeAsStringSync('keep');

      final files = [
        writeTest('test/a_test.dart', _simpleUnitTest),
        writeTest('test/b_test.dart', _simpleUnitTest),
        writeTest('test/c_test.dart', _simpleUnitTest),
      ];

      generateTestBundles(testFiles: files, root: tempDir.path, shardCount: 2);

      expect(stale.existsSync(), isFalse);
      expect(unrelated.existsSync(), isTrue);
    });

    test('skips bundling when bundleable.length <= shardCount', () {
      final outDir = Directory(
        p.join(tempDir.path, '.dart_tool', 'check_bundles'),
      )..createSync(recursive: true);
      final stale = File(p.join(outDir.path, 'bundle_0_test.dart'))
        ..writeAsStringSync('// stale');

      final files = [
        writeTest('test/a_test.dart', _simpleUnitTest),
        writeTest('test/b_test.dart', _simpleUnitTest),
      ];

      final plan = generateTestBundles(
        testFiles: files,
        root: tempDir.path,
        shardCount: 4,
      );

      expect(plan.bundledCount, 0);
      expect(plan.bundleFiles, isEmpty);
      expect(plan.isolatedFiles, files);
      expect(stale.existsSync(), isFalse);
    });
  });
}
