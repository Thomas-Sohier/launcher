// Linux sysfs backend for built-in controller rumble intensity.
//
// Discovers the first HID device exposing a `rumble_intensity` sysfs attribute
// under `/sys/bus/hid/devices/` unless an explicit [path] is provided.
// Write access is granted to the `input` group via
// `deploy/udev/99-switch-launcher-legion-go.rules`.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';

typedef RumbleReadFile = Future<String> Function(String path);
typedef RumbleWriteFile = Future<void> Function(String path, String value);
typedef RumbleFileExists = bool Function(String path);
typedef RumbleListDirs = List<String> Function(String root);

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

class LinuxRumble implements RumblePort {
  LinuxRumble({
    String? path,
    this.hidDevicesRoot = defaultHidDevicesRoot,
    RumbleReadFile? readFile,
    RumbleWriteFile? writeFile,
    RumbleFileExists? exists,
    RumbleListDirs? listHidDirs,
  }) : _explicitPath =
           path ?? (exists != null && listHidDirs == null ? defaultPath : null),
       _read = readFile ?? _defaultRead,
       _write = writeFile ?? _defaultWrite,
       _exists = exists ?? _defaultExists,
       _listHidDirs = listHidDirs ?? _defaultListDirs;

  static const defaultHidDevicesRoot = '/sys/bus/hid/devices';
  static const defaultPath =
      '/sys/class/leds/go:rgb:joystick_rings/device/rumble_intensity';

  final String? _explicitPath;
  final String hidDevicesRoot;
  final RumbleReadFile _read;
  final RumbleWriteFile _write;
  final RumbleFileExists _exists;
  final RumbleListDirs _listHidDirs;

  String? _cachedPath;
  bool _probed = false;

  String? _resolvePath() {
    if (_explicitPath != null) return _explicitPath;
    if (_probed) return _cachedPath;
    _probed = true;
    for (final dir in _listHidDirs(hidDevicesRoot)) {
      final candidate = p.join(dir, 'rumble_intensity');
      if (_exists(candidate)) {
        return _cachedPath = candidate;
      }
    }
    if (_exists(defaultPath)) {
      return _cachedPath = defaultPath;
    }
    return _cachedPath = null;
  }

  @override
  bool isAvailable() {
    final target = _resolvePath();
    return target != null && _exists(target);
  }

  @override
  Future<RumbleIntensity?> read() async {
    final target = _resolvePath();
    if (target == null || !_exists(target)) return null;
    try {
      final raw = (await _read(target)).trim();
      return RumbleIntensity.values.asNameMap()[raw];
    } on FileSystemException catch (e) {
      if (_isDeviceGone(e)) _probed = false;
      throw RumbleException('Could not read rumble intensity: ${e.message}');
    } on Object catch (e) {
      throw RumbleException('Could not read rumble intensity: $e');
    }
  }

  @override
  Future<void> setIntensity(RumbleIntensity intensity) async {
    final target = _resolvePath();
    if (target == null || !_exists(target)) return;
    try {
      // Avoid rewriting the same value: some controller firmwares buzz on
      // every write to rumble_intensity, including on boot.
      try {
        final current = (await _read(target)).trim();
        if (current == intensity.name) return;
      } on FileSystemException {
        // Proceed with write so real write failures are still reported.
      }
      await _write(target, intensity.name);
    } on FileSystemException catch (e) {
      if (_isDeviceGone(e)) _probed = false;
      throw RumbleException('Could not set rumble intensity: ${e.message}');
    } on Object catch (e) {
      throw RumbleException('Could not set rumble intensity: $e');
    }
  }

  static bool _isDeviceGone(FileSystemException error) {
    final code = error.osError?.errorCode;
    return code == 2 || code == 19 || code == 110;
  }

  @override
  Future<void> dispose() async {}
}
