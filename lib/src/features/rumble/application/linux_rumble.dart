// Linux sysfs backend for Legion Go controller rumble intensity
// (`/sys/class/leds/go:rgb:joystick_rings/device/rumble_intensity`).
//
// Write access is granted to the `input` group via
// `deploy/udev/99-switch-launcher-legion-go.rules`.

import 'dart:io';

import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';

typedef RumbleReadFile = Future<String> Function(String path);
typedef RumbleWriteFile = Future<void> Function(String path, String value);
typedef RumbleFileExists = bool Function(String path);

Future<String> _defaultRead(String path) => File(path).readAsString();
Future<void> _defaultWrite(String path, String value) =>
    File(path).writeAsString(value);
bool _defaultExists(String path) => File(path).existsSync();

class LinuxRumble implements RumblePort {
  LinuxRumble({
    this.path = defaultPath,
    RumbleReadFile? readFile,
    RumbleWriteFile? writeFile,
    RumbleFileExists? exists,
  }) : _read = readFile ?? _defaultRead,
       _write = writeFile ?? _defaultWrite,
       _exists = exists ?? _defaultExists;

  static const defaultPath =
      '/sys/class/leds/go:rgb:joystick_rings/device/rumble_intensity';

  final String path;
  final RumbleReadFile _read;
  final RumbleWriteFile _write;
  final RumbleFileExists _exists;

  @override
  bool isAvailable() => _exists(path);

  @override
  Future<RumbleIntensity?> read() async {
    if (!isAvailable()) return null;
    try {
      final raw = (await _read(path)).trim();
      return RumbleIntensity.values.asNameMap()[raw];
    } on FileSystemException catch (e) {
      throw RumbleException('Could not read rumble intensity: ${e.message}');
    } on Object catch (e) {
      throw RumbleException('Could not read rumble intensity: $e');
    }
  }

  @override
  Future<void> setIntensity(RumbleIntensity intensity) async {
    if (!isAvailable()) return;
    try {
      // Avoid rewriting the same value: Legion Go firmware buzzes 3 times on
      // every write to rumble_intensity, including on boot.
      try {
        final current = (await _read(path)).trim();
        if (current == intensity.name) return;
      } on FileSystemException {
        // Proceed with write so real write failures are still reported.
      }
      await _write(path, intensity.name);
    } on FileSystemException catch (e) {
      throw RumbleException('Could not set rumble intensity: ${e.message}');
    } on Object catch (e) {
      throw RumbleException('Could not set rumble intensity: $e');
    }
  }

  @override
  Future<void> dispose() async {}
}
