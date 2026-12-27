// Linux sysfs backend for Legion Go joystick ring LEDs
// (`/sys/class/leds/go:rgb:joystick_rings/`).
//
// All attributes are world-writable (-rw-rw-rw-) on Bazzite / hid-lenovo-go,
// so no root privileges or udev rules are needed.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/led/application/led_port.dart';

typedef LedReadFile = Future<String> Function(String path);
typedef LedWriteFile = Future<void> Function(String path, String value);
typedef LedFileExists = bool Function(String path);

Future<String> _defaultRead(String path) => File(path).readAsString();
Future<void> _defaultWrite(String path, String value) =>
    File(path).writeAsString(value);
bool _defaultExists(String path) => File(path).existsSync();

class LinuxLed implements LedPort {
  LinuxLed({
    this.basePath = defaultBasePath,
    LedReadFile? readFile,
    LedWriteFile? writeFile,
    LedFileExists? exists,
  }) : _read = readFile ?? _defaultRead,
       _write = writeFile ?? _defaultWrite,
       _exists = exists ?? _defaultExists;

  static const defaultBasePath = '/sys/class/leds/go:rgb:joystick_rings';

  final String basePath;
  final LedReadFile _read;
  final LedWriteFile _write;
  final LedFileExists _exists;

  String get _enabledPath => p.join(basePath, 'enabled');
  String get _modePath => p.join(basePath, 'mode');
  String get _profilePath => p.join(basePath, 'profile');
  String get _effectPath => p.join(basePath, 'effect');
  String get _brightnessPath => p.join(basePath, 'brightness');
  String get _maxBrightnessPath => p.join(basePath, 'max_brightness');
  String get _multiIntensityPath => p.join(basePath, 'multi_intensity');
  String get _multiMaxIntensityPath => p.join(basePath, 'multi_max_intensity');

  /// After startup or a USB disconnect/timeout, `hid-lenovo-go` can keep
  /// `mode=custom`/`effect=monocolor` cached in sysfs while the hardware is
  /// stuck in firmware-default rainbow. Force a profile/mode resync once.
  bool _needsResync = true;

  @override
  bool get isSupported => _exists(_enabledPath) && _exists(_multiIntensityPath);

  @override
  Future<void> setOff() async {
    if (!isSupported) return;
    try {
      await _write(_enabledPath, 'false');
    } on Object catch (e) {
      final gone = _isDeviceGone(e);
      if (gone) _needsResync = true;
      throw LedException(
        'Could not turn LEDs off: $e',
        deviceUnavailable: gone,
      );
    }
  }

  @override
  Future<void> setColor(LedColor color, {int brightnessPercent = 20}) async {
    if (!isSupported) return;
    try {
      final (maxR, maxG, maxB) = await _readMaxRgb();
      final maxBrightness = await _readMaxBrightness();
      final r = _scale(color.red, maxR);
      final g = _scale(color.green, maxG);
      final b = _scale(color.blue, maxB);
      final brightness = (brightnessPercent.clamp(0, 100) * maxBrightness / 100)
          .round()
          .clamp(0, maxBrightness);
      if (_needsResync) {
        if (_exists(_profilePath)) {
          await _write(_profilePath, '1');
        }
        if (_exists(_modePath)) {
          await _write(_modePath, 'dynamic');
        }
      }
      if (_exists(_modePath)) {
        await _write(_modePath, 'custom');
      }
      if (_exists(_effectPath)) {
        await _write(_effectPath, 'monocolor');
      }
      await _write(_multiIntensityPath, '$r $g $b');
      if (_exists(_brightnessPath)) {
        await _write(_brightnessPath, '$brightness');
      }
      await _write(_enabledPath, 'true');
      _needsResync = false;
    } on LedException {
      rethrow;
    } on Object catch (e) {
      final gone = _isDeviceGone(e);
      if (gone) _needsResync = true;
      throw LedException(
        'Could not set LED colour: $e',
        deviceUnavailable: gone,
      );
    }
  }

  /// Linux `ENOENT` (2), `ENODEV` (19), and `ETIMEDOUT` (110): device
  /// unplugged, re-enumerating, or briefly unresponsive over USB HID.
  static bool _isDeviceGone(Object error) {
    if (error is! FileSystemException) return false;
    final code = error.osError?.errorCode;
    return code == 2 || code == 19 || code == 110;
  }

  static int _scale(int channel, int max) =>
      (channel.clamp(0, 255) * max / 255).round().clamp(0, max);

  Future<(int, int, int)> _readMaxRgb() async {
    if (!_exists(_multiMaxIntensityPath)) return (100, 100, 100);
    try {
      final raw = (await _read(_multiMaxIntensityPath)).trim();
      final parts = raw.split(RegExp(r'\s+'));
      if (parts.length == 3) {
        final r = int.tryParse(parts[0]);
        final g = int.tryParse(parts[1]);
        final b = int.tryParse(parts[2]);
        if (r != null && g != null && b != null && r > 0 && g > 0 && b > 0) {
          return (r, g, b);
        }
      }
    } on Object {
      // Fall back to the standard 0..100 scale.
    }
    return (100, 100, 100);
  }

  Future<int> _readMaxBrightness() async {
    if (!_exists(_maxBrightnessPath)) return 100;
    try {
      final raw = (await _read(_maxBrightnessPath)).trim();
      final parsed = int.tryParse(raw);
      if (parsed != null && parsed > 0) return parsed;
    } on Object {
      // Fall back to the standard 0..100 scale.
    }
    return 100;
  }

  @override
  Future<void> dispose() async {}
}
