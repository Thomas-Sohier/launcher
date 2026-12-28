// Linux sysfs backend for built-in controller rumble intensity.
//
// Discovers the first HID device exposing a `rumble_intensity` sysfs attribute
// under `/sys/bus/hid/devices/` unless an explicit [path] is provided.
// Write access is granted to the `input` group via
// `deploy/udev/99-switch-launcher-legion-go.rules`.
//
// All operations go through [SysfsFs] (zero `*Sync` calls).

import 'dart:io';

import 'package:launcher_hardware/src/rumble_intensity.dart';
import 'package:launcher_hardware/src/rumble_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;

typedef RumbleReadFile = Future<String> Function(String path);
typedef RumbleWriteFile = Future<void> Function(String path, String value);
typedef RumbleFileExists = Future<bool> Function(String path);
typedef RumbleListDirs = Future<List<String>> Function(String root);

class LinuxRumble implements RumblePort {
  LinuxRumble({
    String? path,
    this.hidDevicesRoot = defaultHidDevicesRoot,
    SysfsFs fs = const LinuxSysfsFs(),
    RumbleReadFile? readFile,
    RumbleWriteFile? writeFile,
    RumbleFileExists? exists,
    RumbleListDirs? listHidDirs,
  }) : _explicitPath =
           path ?? (exists != null && listHidDirs == null ? defaultPath : null),
       _fs = fs,
       _read = readFile ?? ((p) async => (await fs.read(p)) ?? ''),
       _write = writeFile ?? fs.write,
       _existsOverride = exists,
       _listDirsOverride = listHidDirs;

  static const defaultHidDevicesRoot = '/sys/bus/hid/devices';
  static const defaultPath =
      '/sys/class/leds/go:rgb:joystick_rings/device/rumble_intensity';

  final String? _explicitPath;
  final String hidDevicesRoot;
  final SysfsFs _fs;
  final RumbleReadFile _read;
  final RumbleWriteFile _write;
  final RumbleFileExists? _existsOverride;
  final RumbleListDirs? _listDirsOverride;

  String? _cachedPath;
  bool _probed = false;

  Future<bool> _existsAsync(String path) async {
    final override = _existsOverride;
    if (override != null) return override(path);
    return _fs.exists(path);
  }

  Future<List<String>> _listDirsAsync(String root) async {
    final override = _listDirsOverride;
    if (override != null) return override(root);
    return _fs.listDirs(root);
  }

  Future<String?> _resolvePathAsync() async {
    if (_explicitPath != null) return _explicitPath;
    if (_probed) return _cachedPath;
    _probed = true;
    for (final dir in await _listDirsAsync(hidDevicesRoot)) {
      final candidate = p.join(dir, 'rumble_intensity');
      if (await _existsAsync(candidate)) {
        return _cachedPath = candidate;
      }
    }
    if (await _existsAsync(defaultPath)) {
      return _cachedPath = defaultPath;
    }
    return _cachedPath = null;
  }

  @override
  Future<bool> isAvailable() async {
    final target = await _resolvePathAsync();
    if (target == null) return false;
    return _existsAsync(target);
  }

  @override
  Future<RumbleIntensity?> read() async {
    final target = await _resolvePathAsync();
    if (target == null || !await _existsAsync(target)) return null;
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
    final target = await _resolvePathAsync();
    if (target == null || !await _existsAsync(target)) return;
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
