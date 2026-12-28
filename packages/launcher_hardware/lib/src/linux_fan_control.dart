// Linux sysfs `hwmon` backend for [FanControlPort].
//
// Discovers fan channels (`fan1_input`..`fan4_input`) across
// `/sys/class/hwmon/hwmon*`. When a channel also exposes a writable
// `fan<N>_target` attribute (for example via `lenovo_wmi_other` or standard
// hwmon fan drivers), marks it as controllable; writing `0` restores automatic
// firmware control.

import 'dart:async';
import 'dart:io';

import 'package:launcher_hardware/src/fan_control_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;

typedef FanReadFile = Future<String?> Function(String path);
typedef FanWriteFile = Future<void> Function(String path, String value);
typedef FanListDirs = Future<List<String>> Function(String path);
typedef FanFileWritable = FutureOr<bool> Function(String path);

class _DiscoveredFan {
  const _DiscoveredFan({
    required this.id,
    required this.inputPath,
    required this.targetPath,
    required this.controllable,
  });

  final String id;
  final String inputPath;
  final String? targetPath;
  final bool controllable;
}

class LinuxFanControl implements FanControlPort {
  LinuxFanControl({
    this.sysClassRoot = '/sys/class',
    SysfsFs fs = const LinuxSysfsFs(),
    FanReadFile? readFile,
    FanWriteFile? writeFile,
    FanListDirs? listDirs,
    FanFileWritable? isWritable,
  }) : _readFile = readFile ?? fs.read,
       _writeFile = writeFile ?? fs.write,
       _listDirs = listDirs ?? fs.listDirs,
       _isWritable = isWritable ?? fs.isWritable;

  final String sysClassRoot;
  final FanReadFile _readFile;
  final FanWriteFile _writeFile;
  final FanListDirs _listDirs;
  final FanFileWritable _isWritable;

  static const _maxChannelsPerHwmon = 4;

  Future<List<_DiscoveredFan>> _discover() async {
    final hwmonDirs = await _listDirs(p.join(sysClassRoot, 'hwmon'));
    final fans = <_DiscoveredFan>[];
    for (final dir in hwmonDirs) {
      final name = (await _readFile(p.join(dir, 'name')))?.trim();
      final prefix = (name == null || name.isEmpty) ? p.basename(dir) : name;
      for (var i = 1; i <= _maxChannelsPerHwmon; i++) {
        final inputPath = p.join(dir, 'fan${i}_input');
        final raw = await _readFile(inputPath);
        if (raw == null) continue;
        final rpm = int.tryParse(raw.trim());
        if (rpm == null || rpm < 0) continue;
        final targetPath = p.join(dir, 'fan${i}_target');
        final controllable = await _isWritable(targetPath);
        fans.add(
          _DiscoveredFan(
            id: '$prefix:fan$i',
            inputPath: inputPath,
            targetPath: controllable ? targetPath : null,
            controllable: controllable,
          ),
        );
      }
    }
    return fans;
  }

  @override
  Future<List<FanReading>> readFans() async {
    final discovered = await _discover();
    final readings = <FanReading>[];
    for (final fan in discovered) {
      final rawRpm = await _readFile(fan.inputPath);
      final rpm = rawRpm == null ? null : int.tryParse(rawRpm.trim());
      if (rpm == null || rpm < 0) continue;
      int? targetRpm;
      var mode = FanMode.auto;
      if (fan.targetPath case final targetPath?) {
        final rawTarget = await _readFile(targetPath);
        final parsed = rawTarget == null
            ? null
            : int.tryParse(rawTarget.trim());
        if (parsed != null && parsed > 0) {
          targetRpm = parsed;
          mode = FanMode.manual;
        }
      }
      readings.add(
        FanReading(
          id: fan.id,
          rpm: rpm,
          mode: mode,
          targetRpm: targetRpm,
          controllable: fan.controllable,
        ),
      );
    }
    return List.unmodifiable(readings);
  }

  @override
  Future<bool> isControllable() async {
    final discovered = await _discover();
    return discovered.any((f) => f.controllable);
  }

  Future<_DiscoveredFan> _resolveControllable(String? fanId) async {
    final discovered = await _discover();
    final controllable = discovered.where((f) => f.controllable).toList();
    if (controllable.isEmpty) {
      throw const FanControlException('No controllable fan channel found');
    }
    if (fanId == null) return controllable.first;
    for (final fan in controllable) {
      if (fan.id == fanId) return fan;
    }
    throw FanControlException('Unknown or non-controllable fan: $fanId');
  }

  @override
  Future<void> setTargetRpm(int rpm, {String? fanId}) async {
    if (rpm < 0) {
      throw FanControlException('Invalid target RPM: $rpm');
    }
    final fan = await _resolveControllable(fanId);
    try {
      await _writeFile(fan.targetPath!, '$rpm');
    } on FileSystemException catch (e) {
      throw FanControlException('Could not set fan target RPM: ${e.message}');
    } on Object catch (e) {
      throw FanControlException('Could not set fan target RPM: $e');
    }
  }

  @override
  Future<void> setAuto({String? fanId}) => setTargetRpm(0, fanId: fanId);

  @override
  Future<void> dispose() async {}
}
