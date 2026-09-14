import 'dart:io';

import 'moonlight_command.dart';

class MoonlightException implements Exception {
  const MoonlightException(this.message, {this.exitCode});
  final String message;
  final int? exitCode;

  @override
  String toString() => 'MoonlightException: $message';
}

class MoonlightResult {
  const MoonlightResult({
    required this.stdout,
    required this.stderr,
    required this.exitCode,
  });

  final String stdout;
  final String stderr;
  final int exitCode;
}

typedef MoonlightProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

class MoonlightClient {
  MoonlightClient({
    this.executable = 'moonlight',
    MoonlightProcessRunner? processRunner,
  }) : _processRunner = processRunner ?? Process.run;

  final String executable;
  final MoonlightProcessRunner _processRunner;

  Future<String> version() async {
    // Embedded prints its version while handling the help action.
    final result = await _processRunner(executable, const ['help']);
    final output = '${result.stdout}\n${result.stderr}';
    final match = RegExp(r'Moonlight Embedded ([^\s]+)').firstMatch(output);
    if (match == null) {
      throw const MoonlightException('Moonlight Embedded was not detected');
    }
    return match.group(1)!;
  }

  /// Uses Moonlight Embedded's built-in mDNS lookup and returns the first
  /// Sunshine address it finds.
  Future<String?> discoverHost() async {
    final result = await _processRunner(
      executable,
      MoonlightCommand.list().processArguments,
    );
    final output = '${result.stdout}\n${result.stderr}';
    final match = RegExp(r'Connecting to (.+?)\.\.\.').firstMatch(output);
    return match?.group(1);
  }

  Future<void> pair(String host, String pin) async {
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      throw const MoonlightException('Pairing PIN must contain four digits');
    }
    final result = await run(MoonlightCommand.pair(host, pin: pin));
    final output = '${result.stdout}\n${result.stderr}';
    if (!output.contains('Succesfully paired')) {
      final failure = RegExp(r'Failed to pair[^\n]*').firstMatch(output);
      throw MoonlightException(
        failure?.group(0) ?? 'Moonlight pairing was not confirmed',
      );
    }
  }

  Future<MoonlightResult> run(MoonlightCommand command) async {
    final result = await _processRunner(executable, command.processArguments);
    final output = MoonlightResult(
      stdout: '${result.stdout}',
      stderr: '${result.stderr}',
      exitCode: result.exitCode,
    );
    if (result.exitCode != 0) {
      final message = output.stderr.trim().isNotEmpty
          ? output.stderr.trim()
          : output.stdout.trim();
      throw MoonlightException(
        message.isEmpty ? 'Moonlight command failed' : message,
        exitCode: result.exitCode,
      );
    }
    return output;
  }
}
