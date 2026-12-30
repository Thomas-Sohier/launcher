import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../tool/check/change_graph.dart';
import '../../tool/check/step_cache.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('check_incremental_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  void writeRepoFile(String relPath, String content) {
    final file = File(p.join(tempDir.path, relPath));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  WorkspaceGraph buildSampleWorkspace() {
    writeRepoFile('pubspec.yaml', '''
name: switch_launcher
workspace:
  - packages/pkg_core
  - packages/pkg_mid
  - packages/pkg_top
  - packages/pkg_isolated
''');
    writeRepoFile('packages/pkg_core/pubspec.yaml', '''
name: pkg_core
dependencies:
  path: ^1.9.0
''');
    writeRepoFile('packages/pkg_mid/pubspec.yaml', '''
name: pkg_mid
dependencies:
  pkg_core: ^0.1.0
  flutter:
    sdk: flutter
''');
    writeRepoFile('packages/pkg_top/pubspec.yaml', '''
name: pkg_top
dev_dependencies:
  pkg_mid: ^0.1.0
''');
    writeRepoFile('packages/pkg_isolated/pubspec.yaml', '''
name: pkg_isolated
dependencies:
  path: ^1.9.0
''');
    return loadWorkspaceGraph(tempDir.path);
  }

  group('WorkspaceGraph and affectedPackages', () {
    test('propagates changes transitively through reverse dependencies', () {
      final graph = buildSampleWorkspace();

      expect(
        affectedPackages(
          graph: graph,
          changedFiles: const <String>['packages/pkg_core/lib/core.dart'],
        ),
        <String>['pkg_core', 'pkg_mid', 'pkg_top'],
      );

      expect(
        affectedPackages(
          graph: graph,
          changedFiles: const <String>['packages/pkg_mid/lib/mid.dart'],
        ),
        <String>['pkg_mid', 'pkg_top'],
      );

      expect(
        affectedPackages(
          graph: graph,
          changedFiles: const <String>[
            'packages/pkg_isolated/test/isolated_test.dart',
          ],
        ),
        <String>['pkg_isolated'],
      );

      expect(
        affectedPackages(
          graph: graph,
          changedFiles: const <String>['lib/src/app.dart'],
        ),
        isEmpty,
      );
    });

    test('global invalidators select all workspace packages', () {
      final graph = buildSampleWorkspace();

      for (final invalidator in const <String>[
        'pubspec.yaml',
        'pubspec.lock',
        'analysis_options.yaml',
      ]) {
        expect(
          affectedPackages(graph: graph, changedFiles: <String>[invalidator]),
          <String>['pkg_core', 'pkg_isolated', 'pkg_mid', 'pkg_top'],
          reason: '$invalidator should invalidate every workspace package',
        );
      }
    });

    test('loads the real repository workspace graph', () {
      final graph = loadWorkspaceGraph(Directory.current.path);
      expect(graph.rootPackageName, 'switch_launcher');
      expect(
        affectedPackages(
          graph: graph,
          changedFiles: const <String>[
            'packages/launcher_system_core/lib/launcher_system_core.dart',
          ],
        ),
        containsAll(<String>[
          'launcher_system_core',
          'launcher_hardware',
          'launcher_network',
        ]),
      );
    });
  });

  group('affectedNative', () {
    test('filters native/daemon and native/embedder independently', () {
      expect(
        affectedNative(const <String>['native/daemon/src/main.c']),
        <String>['daemon'],
      );
      expect(
        affectedNative(const <String>['native/embedder/CMakeLists.txt']),
        <String>['embedder'],
      );
      expect(
        affectedNative(const <String>[
          'native/daemon/src/ipc.c',
          'native/embedder/src/main.cc',
        ]),
        <String>['daemon', 'embedder'],
      );
      expect(affectedNative(const <String>['tool/check.dart']), <String>[
        'daemon',
        'embedder',
      ]);
      expect(affectedNative(const <String>['lib/main.dart']), isEmpty);
    });
  });

  group('affectedAppTests and selectChanges', () {
    const allTests = <String>[
      'test/alpha_test.dart',
      'test/beta_test.dart',
      'test/gamma_test.dart',
      'test/theme_debt_test.dart',
      'test/motion_debt_test.dart',
      'test/layer_deps_test.dart',
    ];

    WorkspaceGraph buildAppFixture() {
      final graph = buildSampleWorkspace();

      // Workspace package library files.
      writeRepoFile('packages/pkg_core/lib/core.dart', 'const coreVal = 1;\n');
      writeRepoFile('packages/pkg_mid/lib/mid.dart', '''
import 'package:pkg_core/core.dart';
const midVal = coreVal + 1;
''');

      // lib/ files with import, export, part, part of, and comments.
      writeRepoFile('lib/src/leaf.dart', '''
part 'leaf_part.dart';
const leafVal = 42;
''');
      writeRepoFile('lib/src/leaf_part.dart', '''
part of 'leaf.dart';
const leafPartVal = 43;
''');
      writeRepoFile('lib/src/barrel.dart', '''
export 'leaf.dart';
''');
      writeRepoFile('lib/src/mid_consumer.dart', '''
import 'package:pkg_mid/mid.dart';
const usedMid = midVal;
''');
      writeRepoFile('lib/src/unrelated.dart', '''
// import 'package:switch_launcher/src/leaf.dart';
/* export 'package:switch_launcher/src/barrel.dart'; */
const unrelatedVal = 0;
''');

      // test/ files.
      writeRepoFile('test/support/helper.dart', '''
import 'package:switch_launcher/src/barrel.dart';
const helperVal = leafVal;
''');
      writeRepoFile('test/alpha_test.dart', '''
import 'support/helper.dart';
void main() {}
''');
      writeRepoFile('test/beta_test.dart', '''
import 'package:switch_launcher/src/mid_consumer.dart';
void main() {}
''');
      writeRepoFile('test/gamma_test.dart', '''
import 'package:switch_launcher/src/unrelated.dart';
void main() {}
''');
      writeRepoFile('test/theme_debt_test.dart', 'void main() {}\n');
      writeRepoFile('test/motion_debt_test.dart', 'void main() {}\n');
      writeRepoFile('test/layer_deps_test.dart', 'void main() {}\n');

      return graph;
    }

    test('resolves transitive import, export, part, and relative edges', () {
      final graph = buildAppFixture();

      // Editing a part file invalidates its library, the re-export barrel,
      // the test helper, and alpha_test (plus the 3 guard tests), but not
      // beta_test or gamma_test (whose comment mentions leaf.dart).
      final selected = affectedAppTests(
        root: tempDir.path,
        graph: graph,
        changedFiles: const <String>['lib/src/leaf_part.dart'],
        allAppTests: allTests,
      );

      expect(selected, <String>[
        'test/alpha_test.dart',
        'test/layer_deps_test.dart',
        'test/motion_debt_test.dart',
        'test/theme_debt_test.dart',
      ]);
    });

    test('propagates workspace package edits into dependent app tests', () {
      final graph = buildAppFixture();

      // Editing pkg_core affects pkg_mid -> lib/src/mid_consumer.dart ->
      // test/beta_test.dart (+ guard tests).
      final selected = affectedAppTests(
        root: tempDir.path,
        graph: graph,
        changedFiles: const <String>['packages/pkg_core/lib/core.dart'],
        allAppTests: allTests,
      );

      expect(selected, <String>[
        'test/beta_test.dart',
        'test/layer_deps_test.dart',
        'test/motion_debt_test.dart',
        'test/theme_debt_test.dart',
      ]);
    });

    test('non-dart doc edits do not trigger guard tests or app tests', () {
      final graph = buildAppFixture();

      final selection = selectChanges(
        root: tempDir.path,
        graph: graph,
        changedFiles: const <String>{'README.md'},
        allAppTests: allTests,
      );

      expect(selection.fullRun, isFalse);
      expect(selection.packages, isEmpty);
      expect(selection.nativeProjects, isEmpty);
      expect(selection.appTests, isEmpty);
      expect(selection.runFormat, isFalse);
      expect(selection.runAnalyze, isFalse);
    });

    test('global invalidators select all app tests', () {
      final graph = buildAppFixture();

      for (final invalidator in const <String>[
        'pubspec.lock',
        'test/flutter_test_config.dart',
        'tool/check.dart',
        'assets/icons/app.png',
        'config/default.toml',
      ]) {
        final selected = affectedAppTests(
          root: tempDir.path,
          graph: graph,
          changedFiles: <String>[invalidator],
          allAppTests: allTests,
        );
        expect(
          selected,
          [...allTests]..sort(),
          reason: '$invalidator should select all app tests',
        );
      }
    });

    test('null changedFiles falls back to a full run', () {
      final graph = buildAppFixture();

      final selection = selectChanges(
        root: tempDir.path,
        graph: graph,
        changedFiles: null,
        allAppTests: allTests,
      );

      expect(selection.fullRun, isTrue);
      expect(selection.packages, graph.packages);
      expect(selection.nativeProjects, <String>['daemon', 'embedder']);
      expect(selection.appTests, [...allTests]..sort());
      expect(selection.runFormat, isTrue);
      expect(selection.runAnalyze, isTrue);
    });

    test('changedFilesFromGit returns null outside a git repo', () async {
      final result = await changedFilesFromGit(tempDir.path);
      expect(result, isNull);
    });
  });

  group('StepCache', () {
    test('hits after recordPass and misses on edit, add, delete, or salt', () {
      writeRepoFile('src/a.dart', 'const a = 1;\n');
      writeRepoFile('src/sub/b.dart', 'const b = 2;\n');
      // Ignored directories should not affect the digest.
      writeRepoFile('src/.dart_tool/ignored.txt', 'v1');
      writeRepoFile('src/build/ignored.txt', 'v1');
      writeRepoFile('src/.git/ignored.txt', 'v1');

      final cache = StepCache(p.join(tempDir.path, '.dart_tool/check_cache'));
      String compute([Map<String, String> extra = const <String, String>{}]) =>
          cache.computeHash(
            paths: const <String>['src'],
            root: tempDir.path,
            extra: extra,
          );

      final initialHash = compute(<String, String>{'dart': '3.9.0'});
      expect(cache.isHit('pkg:alpha', initialHash), isFalse);

      cache.recordPass('pkg:alpha', initialHash);
      expect(cache.isHit('pkg:alpha', initialHash), isTrue);

      // Mutating ignored directories keeps the same hash.
      writeRepoFile('src/.dart_tool/ignored.txt', 'v2');
      writeRepoFile('src/build/ignored.txt', 'v2');
      expect(compute(<String, String>{'dart': '3.9.0'}), initialHash);

      // Editing a tracked file changes the hash -> miss.
      writeRepoFile('src/a.dart', 'const a = 2;\n');
      final afterEdit = compute(<String, String>{'dart': '3.9.0'});
      expect(afterEdit, isNot(initialHash));
      expect(cache.isHit('pkg:alpha', afterEdit), isFalse);
      cache.recordPass('pkg:alpha', afterEdit);
      expect(cache.isHit('pkg:alpha', afterEdit), isTrue);

      // Adding a new file changes the hash -> miss.
      writeRepoFile('src/c.dart', 'const c = 3;\n');
      final afterAdd = compute(<String, String>{'dart': '3.9.0'});
      expect(afterAdd, isNot(afterEdit));
      expect(cache.isHit('pkg:alpha', afterAdd), isFalse);

      // Deleting a file changes the hash -> miss.
      File(p.join(tempDir.path, 'src/c.dart')).deleteSync();
      expect(compute(<String, String>{'dart': '3.9.0'}), afterEdit);
      File(p.join(tempDir.path, 'src/sub/b.dart')).deleteSync();
      final afterDelete = compute(<String, String>{'dart': '3.9.0'});
      expect(afterDelete, isNot(afterEdit));
      expect(cache.isHit('pkg:alpha', afterDelete), isFalse);

      // Changing extra salt changes the hash -> miss.
      final afterSalt = compute(<String, String>{'dart': '3.10.0'});
      expect(afterSalt, isNot(afterDelete));
      expect(cache.isHit('pkg:alpha', afterSalt), isFalse);

      // Distinct keys with different punctuation do not collide.
      cache.recordPass('a/b', 'hash1');
      cache.recordPass('a:b', 'hash2');
      expect(cache.isHit('a/b', 'hash1'), isTrue);
      expect(cache.isHit('a:b', 'hash2'), isTrue);
      expect(cache.isHit('a/b', 'hash2'), isFalse);

      // clear() deletes all entries.
      cache.clear();
      expect(cache.isHit('a/b', 'hash1'), isFalse);
    });

    test('handles corrupt cache files without throwing', () {
      final cacheDir = p.join(tempDir.path, '.dart_tool/check_cache');
      final cache = StepCache(cacheDir);
      cache.recordPass('step1', 'expected-hash');

      // Corrupt the written cache file on disk.
      final files = Directory(cacheDir).listSync().whereType<File>().toList();
      expect(files, hasLength(1));

      files.single.writeAsStringSync('{not valid json');
      expect(cache.isHit('step1', 'expected-hash'), isFalse);

      files.single.writeAsStringSync('["json", "array"]');
      expect(cache.isHit('step1', 'expected-hash'), isFalse);

      files.single.writeAsStringSync('{"wrongKey": "expected-hash"}');
      expect(cache.isHit('step1', 'expected-hash'), isFalse);
    });
  });
}
