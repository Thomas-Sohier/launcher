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
    'launcher_moonlight',
    'launcher_moonlight_linux',
  ]) {
    await run('dart', ['test'], directory: 'packages/$package');
  }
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
