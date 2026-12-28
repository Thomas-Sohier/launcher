import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Run from the workspace root: dart run tool/check.dart [--goldens]
/// [--require-native] (fail instead of skipping the C++ steps).
/// Requires flutter and dart on PATH on both Windows and Linux.
/// Checks formatting (read-only), analysis, every package's Dart tests, the
/// application's Flutter tests and the C++ tests of native/. Independent steps
/// run in parallel. The C++ steps are skipped on Windows and on machines
/// without cmake, ninja or a C++ compiler.
Future<void> main(List<String> arguments) async {
  const flags = {'--goldens', '--require-native'};
  if (arguments.any((argument) => !flags.contains(argument))) {
    stderr.writeln(
      'Usage: dart run tool/check.dart [--goldens] [--require-native]',
    );
    exitCode = 64;
    return;
  }
  if (Platform.isWindows && !_unixSocketTestsAreGuarded()) {
    exitCode = 1;
    return;
  }
  final dart = <_Step>[
    for (final package in [
      'launcher_input',
      'launcher_linux_ffi',
      'launcher_input_linux',
      'launcher_input_windows',
      'launcher_gamescope',
      'launcher_input_inputplumber',
      'launcher_daemon_client',
      'launcher_system_core',
      'launcher_audio',
      'launcher_bluetooth',
      'launcher_network',
      'launcher_hardware',
    ])
      _Step('dart', [
        'test',
        '--reporter=failures-only',
      ], directory: 'packages/$package'),
  ];
  final tests =
      Directory('test')
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('_test.dart'))
          .where(
            (file) =>
                arguments.contains('--goldens') ||
                !file.path.endsWith('screenshot_test.dart'),
          )
          .map((file) => file.path)
          .toList()
        ..sort();
  final noNative = await _whyNoNativeTests();
  // Started in this order: the longest first, so it does not end up alone.
  final steps = [
    _Step('flutter', [
      'test',
      '--no-pub',
      '--reporter=failures-only',
      ...tests,
    ], label: 'flutter test (${tests.length} application test files)'),
    _Step('flutter', ['analyze', '--no-pub']),
    // A Flutter package: its tests need the Flutter engine.
    _Step('flutter', [
      'test',
      '--no-pub',
      '--reporter=failures-only',
    ], directory: 'packages/launcher_ui'),
    if (noNative == null) ...[
      _nativeStep('daemon'),
      // Stub mode, even if the build folder was once given an engine: the
      // check downloads nothing.
      _nativeStep('embedder', ['-DFLUTTER_ENGINE_DIR=']),
    ],
    // Read-only: --set-exit-if-changed alone would rewrite the files.
    _Step('dart', [
      'format',
      '--output=none',
      '--set-exit-if-changed',
      'lib',
      'test',
      'tool',
      'packages',
    ]),
    ...dart,
  ];
  final failures = await _runAll(steps);
  if (!arguments.contains('--goldens')) {
    stdout.writeln(
      '\nGolden comparisons excluded; use --goldens to include the existing visual references.',
    );
  }
  if (failures.isNotEmpty) {
    stdout.writeln('\n=== ${failures.length} step(s) FAILED ===');
    failures.forEach(stdout.write);
  }
  if (noNative != null) {
    stdout.writeln('\nSKIPPED, C++ tests NOT run (native/): $noNative.');
  }
  if (failures.isEmpty) {
    stdout.writeln(
      '\nAll ${steps.length} steps passed'
      '${noNative == null ? '' : ' (C++ tests skipped)'}.',
    );
  }
  final skipped = noNative != null && arguments.contains('--require-native');
  exitCode = failures.isEmpty && !skipped ? 0 : 1;
}

/// One step of the check: commands run in order, up to the first failure.
class _Step {
  _Step(
    String executable,
    List<String> arguments, {
    this.directory,
    String? label,
  }) : commands = [
         [executable, ...arguments],
       ],
       name =
           '${directory ?? '.'}: '
           '${label ?? '$executable ${arguments.join(' ')}'}';

  _Step.chain(this.commands, {required this.name}) : directory = null;

  /// Each one is an executable followed by its arguments.
  final List<List<String>> commands;
  final String? directory;
  final String name;
}

/// Configures, builds and tests one C++ project of native/. The build folder is
/// kept for incremental builds, apart from the deployment ones.
_Step _nativeStep(String project, [List<String> options = const []]) {
  final build = 'build/check/$project';
  // Two of these run beside the Dart steps: a share of the cores each.
  final jobs = (Platform.numberOfProcessors ~/ 4).clamp(1, 4);
  return _Step.chain([
    [
      'cmake',
      ...['-S', 'native/$project', '-B', build, '-G', 'Ninja'],
      '-DCMAKE_BUILD_TYPE=Debug',
      ...options,
    ],
    ['cmake', '--build', build, '--parallel', '$jobs'],
    ['ctest', '--test-dir', build, '--output-on-failure'],
  ], name: 'native/$project: cmake, build, ctest');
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
Future<List<String>> _runAll(List<_Step> steps) async {
  final jobs = (Platform.numberOfProcessors ~/ 3).clamp(1, 4);
  stdout.writeln('Running ${steps.length} steps, $jobs at a time.');
  final failures = <String>[];
  var next = 0;
  Future<void> worker() async {
    while (next < steps.length) {
      final step = steps[next++];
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
      if (code != 0) failures.add(block);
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
