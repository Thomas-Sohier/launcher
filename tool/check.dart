import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'check/change_graph.dart';
import 'check/step_cache.dart';
import 'check/test_bundler.dart';

const _usage = '''
Usage: dart run tool/check.dart [options]

  --goldens             include visual golden tests (test/screenshot_test.dart)
  --require-native      fail instead of skipping the C++ steps
  --changed             run only packages, native projects and tests affected
                        by git changes since --base (default: origin/main)
  --base=<ref>          git base ref used with --changed (default: origin/main)
  --shard=<k>/<n>       run only shard k of n (1 <= k <= n) of the app tests
  --concurrency=<N>     override flutter test --concurrency
  --no-cache            ignore and do not read .dart_tool/check_cache/
  --no-bundle           disable test bundling (run each *_test.dart isolated)
  -h, --help            show this help''';

/// Run from the workspace root: `dart run tool/check.dart [options]`.
/// Requires `flutter` and `dart` on PATH on both Windows and Linux.
/// Checks formatting (read-only), analysis, workspace packages, application
/// Flutter tests and the C++ tests of `native/`. Independent steps run in
/// parallel, with content-addressed caching and optional `--changed` /
/// `--shard` / test-bundling acceleration.
Future<void> main(List<String> arguments) async {
  final _CheckOptions options;
  try {
    options = _parseArgs(arguments);
  } on FormatException catch (e) {
    stderr
      ..writeln(e.message)
      ..writeln(_usage);
    exitCode = 64;
    return;
  }
  if (options.showHelp) {
    stdout.writeln(_usage);
    return;
  }
  if (Platform.isWindows && !_unixSocketTestsAreGuarded()) {
    exitCode = 1;
    return;
  }

  final root = Directory.current.path;
  final graph = loadWorkspaceGraph(root);
  final allAppTests = _discoverAppTests(root, includeGoldens: options.goldens);

  late final ChangeSelection selection;
  if (options.changed) {
    final changedFiles = await changedFilesFromGit(root, base: options.baseRef);
    selection = selectChanges(
      root: root,
      graph: graph,
      changedFiles: changedFiles,
      allAppTests: allAppTests,
    );
    if (selection.fullRun) {
      stdout.writeln(
        'Incremental mode (--changed): running full check '
        '(base "${options.baseRef}" unavailable or global file changed).',
      );
    } else {
      stdout.writeln(
        'Incremental mode (--changed vs ${options.baseRef}): '
        '${selection.appTests.length}/${allAppTests.length} app tests, '
        '${selection.packages.length}/${graph.packages.length} packages, '
        '${selection.nativeProjects.length}/2 native.',
      );
    }
  } else {
    selection = ChangeSelection(
      fullRun: true,
      packages: graph.packages,
      nativeProjects: const ['daemon', 'embedder'],
      appTests: allAppTests,
      runFormat: true,
      runAnalyze: true,
    );
  }

  final selectedAppTests = options.shard == null
      ? selection.appTests
      : _sliceShard(selection.appTests, options.shard!.$1, options.shard!.$2);

  final noNative = selection.nativeProjects.isEmpty
      ? null
      : await _whyNoNativeTests();

  final cache = options.useCache
      ? StepCache(p.join(root, '.dart_tool', 'check_cache'))
      : null;
  final sdkSalt = Platform.version.split(' ').first;
  final flutterConcurrency =
      options.concurrency ?? (Platform.numberOfProcessors - 2).clamp(2, 12);

  final steps = <_Step>[];

  // 1. Application Flutter tests (longest step first, with optional bundling).
  if (selectedAppTests.isNotEmpty) {
    final List<String> targets;
    final String label;
    if (options.useBundle && selectedAppTests.length > 8) {
      final shardCount = math.min(8, flutterConcurrency);
      final plan = generateTestBundles(
        testFiles: selectedAppTests,
        root: root,
        shardCount: shardCount,
      );
      targets = plan.allTargets;
      label =
          'flutter test (${selectedAppTests.length} files -> '
          '${plan.bundleFiles.length} bundles + '
          '${plan.isolatedFiles.length} isolated, -j $flutterConcurrency)';
    } else {
      targets = selectedAppTests;
      label =
          'flutter test (${selectedAppTests.length} application test files, '
          '-j $flutterConcurrency)';
    }

    final appCacheInputs = <String>[
      'lib',
      'assets',
      'config',
      'pubspec.yaml',
      'pubspec.lock',
      'analysis_options.yaml',
      'test/flutter_test_config.dart',
      'test/support',
      for (final pkg in graph.packages) '${graph.packageDirs[pkg]!}/lib',
      for (final pkg in graph.packages)
        '${graph.packageDirs[pkg]!}/pubspec.yaml',
      ...selectedAppTests,
      if (options.goldens) 'test/goldens',
    ];
    final appCacheKey = options.shard == null
        ? 'app_tests${options.goldens ? '_goldens' : ''}'
        : 'app_tests_${options.shard!.$1}_of_${options.shard!.$2}'
              '${options.goldens ? '_goldens' : ''}';
    steps.add(
      _Step(
        'flutter',
        [
          'test',
          '--no-pub',
          '--concurrency=$flutterConcurrency',
          '--reporter=failures-only',
          ...targets,
        ],
        label: label,
        cacheKey: appCacheKey,
        cacheHash: cache?.computeHash(
          paths: appCacheInputs,
          root: root,
          extra: {
            'sdk': sdkSalt,
            'goldens': '${options.goldens}',
            'bundle': '${options.useBundle}',
            'tests': selectedAppTests.join('\n'),
          },
        ),
      ),
    );
  }

  // 2. Static analysis via `dart analyze` (no Flutter startup lock contention).
  if (selection.runAnalyze) {
    steps.add(
      _Step(
        'dart',
        ['analyze'],
        cacheKey: 'dart_analyze',
        cacheHash: cache?.computeHash(
          paths: const [
            'lib',
            'test',
            'tool',
            'packages',
            'pubspec.yaml',
            'pubspec.lock',
            'analysis_options.yaml',
          ],
          root: root,
          extra: {'sdk': sdkSalt},
        ),
      ),
    );
  }

  // 3. Flutter UI package tests.
  if (selection.packages.contains('launcher_ui')) {
    steps.add(
      _packageStep(
        pkg: 'launcher_ui',
        graph: graph,
        root: root,
        cache: cache,
        sdkSalt: sdkSalt,
        isFlutter: true,
      ),
    );
  }

  // 4. Native C++ projects.
  if (noNative == null) {
    for (final project in selection.nativeProjects) {
      final optionsList = project == 'embedder'
          ? const ['-DFLUTTER_ENGINE_DIR=']
          : const <String>[];
      steps.add(
        _nativeStep(project, options: optionsList, root: root, cache: cache),
      );
    }
  }

  // 5. Read-only formatting check.
  if (selection.runFormat) {
    steps.add(
      _Step(
        'dart',
        [
          'format',
          '--output=none',
          '--set-exit-if-changed',
          'lib',
          'test',
          'tool',
          'packages',
        ],
        cacheKey: 'dart_format',
        cacheHash: cache?.computeHash(
          paths: const ['lib', 'test', 'tool', 'packages'],
          root: root,
          extra: {'sdk': sdkSalt},
        ),
      ),
    );
  }

  // 6. Pure Dart workspace packages.
  for (final pkg in selection.packages) {
    if (pkg == 'launcher_ui') continue;
    steps.add(
      _packageStep(
        pkg: pkg,
        graph: graph,
        root: root,
        cache: cache,
        sdkSalt: sdkSalt,
        isFlutter: false,
      ),
    );
  }

  if (steps.isEmpty) {
    stdout.writeln('Nothing to check.');
    return;
  }

  final failures = await _runAll(steps, cache: cache);
  if (!options.goldens && selectedAppTests.isNotEmpty) {
    stdout.writeln(
      '\nGolden comparisons excluded; use --goldens to include the existing visual references.',
    );
  }
  if (failures.isNotEmpty) {
    stdout.writeln('\n=== ${failures.length} step(s) FAILED ===');
    failures.forEach(stdout.write);
  }
  if (noNative != null && selection.nativeProjects.isNotEmpty) {
    stdout.writeln('\nSKIPPED, C++ tests NOT run (native/): $noNative.');
  }
  if (failures.isEmpty) {
    stdout.writeln(
      '\nAll ${steps.length} steps passed'
      '${noNative == null ? '' : ' (C++ tests skipped)'}.',
    );
  }
  final skipped =
      noNative != null &&
      selection.nativeProjects.isNotEmpty &&
      options.requireNative;
  exitCode = failures.isEmpty && !skipped ? 0 : 1;
}

final class _CheckOptions {
  const _CheckOptions({
    this.goldens = false,
    this.requireNative = false,
    this.changed = false,
    this.baseRef = 'origin/main',
    this.shard,
    this.concurrency,
    this.useCache = true,
    this.useBundle = true,
    this.showHelp = false,
  });

  final bool goldens;
  final bool requireNative;
  final bool changed;
  final String baseRef;
  final (int, int)? shard;
  final int? concurrency;
  final bool useCache;
  final bool useBundle;
  final bool showHelp;
}

_CheckOptions _parseArgs(List<String> arguments) {
  var goldens = false;
  var requireNative = false;
  var changed = false;
  var baseRef = 'origin/main';
  (int, int)? shard;
  int? concurrency;
  var useCache = true;
  var useBundle = true;
  var showHelp = false;

  for (final arg in arguments) {
    if (arg == '-h' || arg == '--help') {
      showHelp = true;
    } else if (arg == '--goldens') {
      goldens = true;
    } else if (arg == '--require-native') {
      requireNative = true;
    } else if (arg == '--changed') {
      changed = true;
    } else if (arg == '--no-cache') {
      useCache = false;
    } else if (arg == '--no-bundle') {
      useBundle = false;
    } else if (arg.startsWith('--base=')) {
      baseRef = arg.substring('--base='.length).trim();
      if (baseRef.isEmpty) {
        throw const FormatException('--base requires a non-empty git ref');
      }
    } else if (arg.startsWith('--shard=')) {
      final raw = arg.substring('--shard='.length);
      final parts = raw.split('/');
      final k = parts.length == 2 ? int.tryParse(parts[0]) : null;
      final n = parts.length == 2 ? int.tryParse(parts[1]) : null;
      if (k == null || n == null || n < 1 || k < 1 || k > n) {
        throw FormatException(
          'Invalid --shard="$raw". Expected k/n with 1 <= k <= n.',
        );
      }
      shard = (k, n);
    } else if (arg.startsWith('--concurrency=')) {
      final n = int.tryParse(arg.substring('--concurrency='.length));
      if (n == null || n < 1) {
        throw FormatException('Invalid $arg. Expected a positive integer.');
      }
      concurrency = n;
    } else {
      throw FormatException('Unknown option: $arg');
    }
  }

  return _CheckOptions(
    goldens: goldens,
    requireNative: requireNative,
    changed: changed,
    baseRef: baseRef,
    shard: shard,
    concurrency: concurrency,
    useCache: useCache,
    useBundle: useBundle,
    showHelp: showHelp,
  );
}

List<String> _discoverAppTests(String root, {required bool includeGoldens}) {
  final testDir = Directory(p.join(root, 'test'));
  if (!testDir.existsSync()) return const [];
  final files =
      testDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('_test.dart'))
          .where(
            (file) =>
                includeGoldens || !file.path.endsWith('screenshot_test.dart'),
          )
          .map(
            (file) => p.relative(file.path, from: root).replaceAll('\\', '/'),
          )
          .toList()
        ..sort();
  return List<String>.unmodifiable(files);
}

List<String> _sliceShard(List<String> items, int k, int n) => [
  for (var i = 0; i < items.length; i++)
    if (i % n == k - 1) items[i],
];

_Step _packageStep({
  required String pkg,
  required WorkspaceGraph graph,
  required String root,
  required StepCache? cache,
  required String sdkSalt,
  required bool isFlutter,
}) {
  final dir = graph.packageDirs[pkg] ?? 'packages/$pkg';
  final depDirs = <String>{dir};
  final queue = <String>[pkg];
  while (queue.isNotEmpty) {
    final current = queue.removeLast();
    for (final dep in graph.dependencies[current] ?? const <String>{}) {
      final depDir = graph.packageDirs[dep];
      if (depDir != null && depDirs.add(depDir)) queue.add(dep);
    }
  }
  return _Step(
    isFlutter ? 'flutter' : 'dart',
    isFlutter
        ? const ['test', '--no-pub', '--reporter=failures-only']
        : const ['test', '--reporter=failures-only'],
    directory: dir,
    cacheKey: 'pkg_$pkg',
    cacheHash: cache?.computeHash(
      paths: [...depDirs, 'pubspec.lock', 'analysis_options.yaml'],
      root: root,
      extra: {'sdk': sdkSalt},
    ),
  );
}

/// One step of the check: commands run in order, up to the first failure.
class _Step {
  _Step(
    String executable,
    List<String> arguments, {
    this.directory,
    String? label,
    this.cacheKey,
    this.cacheHash,
  }) : commands = [
         [executable, ...arguments],
       ],
       name =
           '${directory ?? '.'}: '
           '${label ?? '$executable ${arguments.join(' ')}'}';

  _Step.chain(
    this.commands, {
    required this.name,
    this.cacheKey,
    this.cacheHash,
  }) : directory = null;

  /// Each one is an executable followed by its arguments.
  final List<List<String>> commands;
  final String? directory;
  final String name;
  final String? cacheKey;
  final String? cacheHash;
}

/// Configures, builds and tests one C++ project of native/. The build folder is
/// kept for incremental builds, apart from the deployment ones.
_Step _nativeStep(
  String project, {
  List<String> options = const [],
  required String root,
  required StepCache? cache,
}) {
  final build = 'build/check/$project';
  // Two of these run beside the Dart steps: a share of the cores each.
  final jobs = (Platform.numberOfProcessors ~/ 4).clamp(1, 4);
  return _Step.chain(
    [
      [
        'cmake',
        ...['-S', 'native/$project', '-B', build, '-G', 'Ninja'],
        '-DCMAKE_BUILD_TYPE=Debug',
        ...options,
      ],
      ['cmake', '--build', build, '--parallel', '$jobs'],
      ['ctest', '--test-dir', build, '--output-on-failure'],
    ],
    name: 'native/$project: cmake, build, ctest',
    cacheKey: 'native_$project',
    cacheHash: cache?.computeHash(
      paths: ['native/$project'],
      root: root,
      extra: {'options': options.join(' ')},
    ),
  );
}

/// Why the C++ tests cannot run here, or null. Only the tools are probed: a
/// missing development library fails the step, with CMake naming it.
Future<String?> _whyNoNativeTests() async {
  if (Platform.isWindows) return 'Linux only';
  Future<bool> runs(String executable) async {
    try {
      return (await Process.run(executable, ['--version'])).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  if (!await runs('cmake')) return 'cmake not found';
  if (!await runs('ninja')) return 'ninja not found';
  final chosen = Platform.environment['CXX'];
  for (final compiler in [
    if (chosen != null) chosen else ...['c++', 'g++', 'clang++'],
  ]) {
    if (await runs(compiler)) return null;
  }
  return 'no C++ compiler found';
}

/// Runs the steps a few at a time (each one starts its own Dart VMs, and the
/// machine has to stay usable). The output of a step is printed in one block
/// when it ends. Returns the blocks of the failed steps.
Future<List<String>> _runAll(List<_Step> steps, {StepCache? cache}) async {
  final jobs = (Platform.numberOfProcessors ~/ 3).clamp(1, 4);
  stdout.writeln('Running ${steps.length} steps, $jobs at a time.');
  final failures = <String>[];
  var next = 0;
  Future<void> worker() async {
    while (next < steps.length) {
      final step = steps[next++];
      final key = step.cacheKey;
      final hash = step.cacheHash;
      if (cache != null &&
          key != null &&
          hash != null &&
          cache.isHit(key, hash)) {
        stdout.writeln('\n--- cached: ${step.name}');
        continue;
      }
      final watch = Stopwatch()..start();
      final output = BytesBuilder(copy: false);
      var code = 0;
      for (final [executable, ...arguments] in step.commands) {
        try {
          final process = await Process.start(
            executable,
            arguments,
            workingDirectory: step.directory,
            runInShell: Platform.isWindows,
          );
          await process.stdin.close();
          final drained = Future.wait([
            process.stdout.forEach(output.add),
            process.stderr.forEach(output.add),
          ]);
          code = await process.exitCode;
          await drained;
        } on ProcessException catch (e) {
          output.add(utf8.encode('$e\n'));
          code = 1;
        }
        if (code != 0) break;
      }
      final text = const Utf8Decoder(
        allowMalformed: true,
      ).convert(output.takeBytes()).trimRight();
      final seconds = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
      final block =
          '\n--- ${code == 0 ? 'ok' : 'FAILED ($code)'} in $seconds s: '
          '${step.name}\n${text.isEmpty ? '' : '$text\n'}';
      stdout.write(block);
      if (code == 0) {
        if (cache != null && key != null && hash != null) {
          cache.recordPass(key, hash);
        }
      } else {
        failures.add(block);
      }
    }
  }

  await Future.wait([for (var i = 0; i < jobs; i++) worker()]);
  return failures;
}

/// Real AF_UNIX sockets (Sway IPC, D-Bus) crash Windows 11 24H2 in afunix.sys
/// (bugcheck 0xD1, the machine reboots). test/flutter_test_config.dart refuses
/// them at runtime for the app tests; this static pass also covers the package
/// tests, and stops before anything runs. A test file that opens one must
/// return before creating it when `Platform.isWindows`.
bool _unixSocketTestsAreGuarded() {
  final risky = RegExp(r'InternetAddressType\.unix|DBusClient[.(]');
  final roots = [
    Directory('test'),
    ...Directory('packages').listSync().whereType<Directory>().map(
      (package) => Directory('${package.path}/test'),
    ),
  ].where((directory) => directory.existsSync());
  final unguarded = [
    for (final root in roots)
      for (final file in root.listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('_test.dart') &&
            !file.path.endsWith('unix_socket_guard_test.dart'))
          if (file.readAsStringSync() case final source
              when risky.hasMatch(source) &&
                  !source.contains('Platform.isWindows'))
            file.path,
  ];
  if (unguarded.isEmpty) return true;
  stderr.writeln(
    'Refusing to run: these tests open real AF_UNIX sockets without a '
    'Windows guard, and afunix.sys bugchecks Windows (0xD1):\n'
    '${unguarded.map((path) => '  $path').join('\n')}\n'
    'Return before creating the socket when Platform.isWindows, or inject a '
    'fake (see test/support/no_unix_sockets.dart).',
  );
  return false;
}
