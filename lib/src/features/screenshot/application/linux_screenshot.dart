// Linux screenshot backend saving PNGs to `~/Pictures/switch-launcher/`.
//
// Uses `grim` (wlroots / Sway / Wayland) with injected command runner, clock
// and directory creation so unit tests run anywhere without touching disk.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/screenshot/application/screenshot_port.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';

typedef ScreenshotMkdir = Future<void> Function(String path);

Future<void> _defaultMkdir(String path) =>
    Directory(path).create(recursive: true);

class LinuxScreenshot implements ScreenshotPort {
  LinuxScreenshot({
    CommandRunner? runner,
    String? directory,
    DateTime Function()? clock,
    ScreenshotMkdir? mkdir,
    Map<String, String>? environment,
  }) : _run = runner ?? Process.run,
       _directory =
           directory ?? _defaultDirectory(environment ?? Platform.environment),
       _clock = clock ?? DateTime.now,
       _mkdir = mkdir ?? _defaultMkdir;

  final CommandRunner _run;
  final String _directory;
  final DateTime Function() _clock;
  final ScreenshotMkdir _mkdir;

  static String _defaultDirectory(Map<String, String> env) {
    final home = env['HOME'] ?? '.';
    return p.join(home, 'Pictures', 'switch-launcher');
  }

  static String fileNameFor(DateTime time) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'screenshot-'
        '${time.year}${two(time.month)}${two(time.day)}-'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}.png';
  }

  static List<String> grimArgv(String fullPath) => ['grim', fullPath];

  @override
  bool get isSupported => true;

  @override
  Future<String> capture() async {
    final name = fileNameFor(_clock());
    final fullPath = p.join(_directory, name);
    try {
      await _mkdir(_directory);
      final argv = grimArgv(fullPath);
      final result = await _run(argv.first, argv.sublist(1));
      if (result.exitCode != 0) {
        final detail = '${result.stderr}'.trim();
        throw ScreenshotException(
          detail.isEmpty
              ? 'Screenshot command failed (${result.exitCode})'
              : detail,
        );
      }
      return name;
    } on ScreenshotException {
      rethrow;
    } on Object catch (e) {
      throw ScreenshotException('Could not take screenshot: $e');
    }
  }
}
