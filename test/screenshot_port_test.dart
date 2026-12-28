import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/features/screenshot/application/linux_screenshot.dart';
import 'package:switch_launcher/src/features/screenshot/application/screenshot_port.dart';

void main() {
  group('LinuxScreenshot', () {
    test(
      'creates directory and calls grim with timestamped PNG path',
      () async {
        final calls = <List<String>>[];
        String? createdDir;
        final port = LinuxScreenshot(
          directory: '/tmp/test-shots',
          clock: () => DateTime(2026, 12, 23, 14, 5, 9),
          mkdir: (path) async => createdDir = path,
          runner: (exe, args) async {
            calls.add([exe, ...args]);
            return ProcessResult(0, 0, '', '');
          },
        );

        final name = await port.capture();
        expect(createdDir, '/tmp/test-shots');
        expect(name, 'screenshot-20261223-140509.png');
        expect(calls, [
          ['grim', '/tmp/test-shots/screenshot-20261223-140509.png'],
        ]);
      },
    );

    test('wraps non-zero exit code in ScreenshotException', () async {
      final port = LinuxScreenshot(
        directory: '/tmp/test-shots',
        mkdir: (_) async {},
        runner: (_, _) async => ProcessResult(0, 1, '', 'compositor failed'),
      );
      await expectLater(port.capture(), throwsA(isA<ScreenshotException>()));
    });

    test(
      'fails cleanly without running grim when probe reports missing',
      () async {
        var ran = false;
        final port = LinuxScreenshot(
          directory: '/tmp/test-shots',
          mkdir: (_) async => fail('mkdir should not run when grim is missing'),
          probe: ProgramProbe(
            environment: const {'PATH': '/usr/bin'},
            exists: (_) async => false,
          ),
          runner: (_, _) async {
            ran = true;
            return ProcessResult(0, 0, '', '');
          },
        );
        await expectLater(port.capture(), throwsA(isA<ScreenshotException>()));
        expect(port.isSupported, isFalse);
        expect(ran, isFalse);
      },
    );
  });

  group('UnsupportedScreenshot', () {
    test('reports unsupported and throws ScreenshotException', () async {
      const port = UnsupportedScreenshot();
      expect(port.isSupported, isFalse);
      await expectLater(port.capture(), throwsA(isA<ScreenshotException>()));
    });
  });
}
