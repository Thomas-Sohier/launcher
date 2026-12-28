import 'dart:io';

import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:test/test.dart';

void main() {
  group('CommandRunner.checked', () {
    test('returns stdout on exit code 0', () async {
      Future<ProcessResult> runner(String exe, List<String> args) async {
        expect(exe, 'echo');
        expect(args, ['hello']);
        return ProcessResult(0, 0, 'hello\n', '');
      }

      expect(await runner.checked(['echo', 'hello']), 'hello\n');
    });

    test('throws CommandException with stderr on non-zero exit', () async {
      Future<ProcessResult> runner(String exe, List<String> args) async =>
          ProcessResult(0, 2, '', 'permission denied\n');

      await expectLater(
        runner.checked(['cmd']),
        throwsA(
          isA<CommandException>().having(
            (e) => e.message,
            'message',
            'permission denied',
          ),
        ),
      );
    });

    test('falls back to exit code when stderr is empty', () async {
      Future<ProcessResult> runner(String exe, List<String> args) async =>
          ProcessResult(0, 127, '', '   ');

      await expectLater(
        runner.checked(['cmd']),
        throwsA(
          isA<CommandException>().having(
            (e) => e.message,
            'message',
            'exit code 127',
          ),
        ),
      );
    });

    test('wraps ProcessException in CommandException', () async {
      Future<ProcessResult> runner(String exe, List<String> args) async =>
          throw const ProcessException('missing', [], 'No such file');

      await expectLater(
        runner.checked(['missing']),
        throwsA(
          isA<CommandException>().having(
            (e) => e.message,
            'message',
            'No such file',
          ),
        ),
      );
    });
  });
}
