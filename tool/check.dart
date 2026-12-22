import 'dart:io';

/// Run from the workspace root: dart run tool/check.dart [--goldens].
/// Requires flutter and dart on PATH on both Windows and Linux.
/// Checks formatting (read-only), analysis, every package's Dart tests and the
/// application's Flutter tests.
Future<void> main(List<String> arguments) async {
  if (arguments.any((argument) => argument != '--goldens')) {
    stderr.writeln('Usage: dart run tool/check.dart [--goldens]');
    exitCode = 64;
    return;
  }
  if (Platform.isWindows && !_unixSocketTestsAreGuarded()) {
    exitCode = 1;
    return;
  }
  var failed = false;
  Future<void> run(
    String executable,
    List<String> args, {
    String? directory,
  }) async {
    stdout.writeln('\n${directory ?? '.'}: $executable ${args.join(' ')}');
    final process = await Process.start(
      executable,
      args,
      workingDirectory: directory,
      runInShell: Platform.isWindows,
      mode: ProcessStartMode.inheritStdio,
    );
    if (await process.exitCode != 0) failed = true;
  }

  // Read-only: --set-exit-if-changed alone would rewrite the files.
  await run('dart', [
    'format',
    '--output=none',
    '--set-exit-if-changed',
    'lib',
    'test',
    'tool',
    'packages',
  ]);
  await run('flutter', ['analyze', '--no-pub']);
  for (final package in [
    'launcher_input',
    'launcher_linux_ffi',
    'launcher_input_linux',
    'launcher_input_windows',
    'launcher_gamescope',
    'launcher_input_inputplumber',
    'launcher_daemon_client',
  ]) {
    await run('dart', ['test'], directory: 'packages/$package');
  }
  // A Flutter package: its tests need the Flutter engine.
  await run('flutter', ['test', '--no-pub'], directory: 'packages/launcher_ui');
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
  await run('flutter', ['test', '--no-pub', ...tests]);
  if (!arguments.contains('--goldens')) {
    stdout.writeln(
      'Golden comparisons excluded; use --goldens to include the existing visual references.',
    );
  }
  exitCode = failed ? 1 : 0;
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
