// Linux sysfs backend for controller joystick ring RGB LEDs
// (e.g. `/sys/class/leds/go:rgb:joystick_rings/` or
// `/sys/class/leds/go_s:rgb:joystick_rings/`).
//
// Discovers the first compatible multicolor LED directory under
// `/sys/class/leds` unless an explicit [basePath] is provided.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/led/application/led_port.dart';

typedef LedReadFile = Future<String> Function(String path);
typedef LedWriteFile = Future<void> Function(String path, String value);
typedef LedFileExists = bool Function(String path);
typedef LedListDirs = List<String> Function(String root);

Future<String> _defaultRead(String path) => File(path).readAsString();
Future<void> _defaultWrite(String path, String value) =>
    File(path).writeAsString(value);
bool _defaultExists(String path) => File(path).existsSync();
List<String> _defaultListDirs(String root) {
  final dir = Directory(root);
  if (!dir.existsSync()) return const [];
  try {
    final entries = <String>[];
    for (final entity in dir.listSync(followLinks: false)) {
      entries.add(entity.path);
    }
    entries.sort();
    return entries;
  } on FileSystemException {
    return const [];
  }
}

class LinuxLed implements LedPort {
  LinuxLed({
    String? basePath,
    this.ledsRoot = defaultLedsRoot,
    LedReadFile? readFile,
    LedWriteFile? writeFile,
    LedFileExists? exists,
    LedListDirs? listDirs,
  }) : _explicitBasePath =
           basePath ??
           (exists != null && listDirs == null ? defaultBasePath : null),
       _read = readFile ?? _defaultRead,
       _write = writeFile ?? _defaultWrite,
       _exists = exists ?? _defaultExists,
       _listDirs = listDirs ?? _defaultListDirs;

  static const defaultLedsRoot = '/sys/class/leds';
  static const defaultBasePath = '/sys/class/leds/go:rgb:joystick_rings';

  final String? _explicitBasePath;
  final String ledsRoot;
  final LedReadFile _read;
  final LedWriteFile _write;
  final LedFileExists _exists;
  final LedListDirs _listDirs;

  String? _cachedBasePath;
  bool _probed = false;

  String? _resolveBasePath() {
    if (_explicitBasePath != null) return _explicitBasePath;
    if (_probed) return _cachedBasePath;
    _probed = true;
    final candidates = _listDirs(ledsRoot);
    String? fallback;
    for (final dir in candidates) {
      if (!_hasLedAttributes(dir)) continue;
      final name = p.basename(dir).toLowerCase();
      if (name.contains('joystick_rings')) {
        return _cachedBasePath = dir;
      }
      if (fallback == null && name.contains(':rgb:')) {
        fallback = dir;
      }
    }
    return _cachedBasePath = fallback;
  }

  bool _hasLedAttributes(String dir) =>
      _exists(p.join(dir, 'enabled')) &&
      _exists(p.join(dir, 'multi_intensity'));

  /// After startup or a USB disconnect/timeout, `hid-lenovo-go` can keep
  /// `mode=custom`/`effect=monocolor` cached in sysfs while the hardware is
  /// stuck in firmware-default rainbow. Force a profile/mode resync once.
  bool _needsResync = true;

  @override
  bool get isSupported {
    final base = _resolveBasePath();
    return base != null && _hasLedAttributes(base);
  }

  @override
  Future<void> setOff() async {
    final base = _resolveBasePath();
    if (base == null || !_hasLedAttributes(base)) return;
    try {
      await _write(p.join(base, 'enabled'), 'false');
    } on Object catch (e) {
      final gone = _isDeviceGone(e);
      if (gone) {
        _needsResync = true;
        _probed = false;
      }
      throw LedException(
        'Could not turn LEDs off: $e',
        deviceUnavailable: gone,
      );
    }
  }

  @override
  Future<void> setColor(LedColor color, {int brightnessPercent = 20}) async {
    final base = _resolveBasePath();
    if (base == null || !_hasLedAttributes(base)) return;
    final enabledPath = p.join(base, 'enabled');
    final modePath = p.join(base, 'mode');
    final profilePath = p.join(base, 'profile');
    final effectPath = p.join(base, 'effect');
    final brightnessPath = p.join(base, 'brightness');
    final maxBrightnessPath = p.join(base, 'max_brightness');
    final multiIntensityPath = p.join(base, 'multi_intensity');
    final multiMaxIntensityPath = p.join(base, 'multi_max_intensity');
    try {
      final (maxR, maxG, maxB) = await _readMaxRgb(multiMaxIntensityPath);
      final maxBrightness = await _readMaxBrightness(maxBrightnessPath);
      final r = _scale(color.red, maxR);
      final g = _scale(color.green, maxG);
      final b = _scale(color.blue, maxB);
      final brightness = (brightnessPercent.clamp(0, 100) * maxBrightness / 100)
          .round()
          .clamp(0, maxBrightness);
      if (_needsResync) {
        if (_exists(profilePath)) {
          await _write(profilePath, '1');
        }
        if (_exists(modePath)) {
          await _write(modePath, 'dynamic');
        }
      }
      if (_exists(modePath)) {
        await _write(modePath, 'custom');
      }
      if (_exists(effectPath)) {
        await _write(effectPath, 'monocolor');
      }
      await _write(multiIntensityPath, '$r $g $b');
      if (_exists(brightnessPath)) {
        await _write(brightnessPath, '$brightness');
      }
      await _write(enabledPath, 'true');
      _needsResync = false;
    } on LedException {
      rethrow;
    } on Object catch (e) {
      final gone = _isDeviceGone(e);
      if (gone) {
        _needsResync = true;
        _probed = false;
      }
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

  Future<(int, int, int)> _readMaxRgb(String multiMaxIntensityPath) async {
    if (!_exists(multiMaxIntensityPath)) return (100, 100, 100);
    try {
      final raw = (await _read(multiMaxIntensityPath)).trim();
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

  Future<int> _readMaxBrightness(String maxBrightnessPath) async {
    if (!_exists(maxBrightnessPath)) return 100;
    try {
      final raw = (await _read(maxBrightnessPath)).trim();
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
