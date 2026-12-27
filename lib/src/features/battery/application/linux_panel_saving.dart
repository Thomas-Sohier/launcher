// Backlight saving of an AMD laptop panel, through the attribute amdgpu puts on
// its eDP connector. It only exists while the kernel leaves the level to user
// space (`amdgpu.abmlevel` not forced), and is root's: the udev rule of
// `deploy/udev/` opens it to the session.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/battery/application/panel_saving_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

typedef PanelListEntries = Future<List<String>> Function(String directory);
typedef PanelCanWrite = Future<bool> Function(String path);
typedef PanelWriteFile = Future<void> Function(String path, String value);

Future<List<String>> _list(String directory) async {
  final dir = Directory(directory);
  if (!await dir.exists()) return const [];
  return [await for (final entry in dir.list()) p.basename(entry.path)];
}

/// Opened without being written: the attribute has no other way to say so.
Future<bool> _canWrite(String path) async {
  try {
    final file = await File(path).open(mode: FileMode.writeOnlyAppend);
    await file.close();
    return true;
  } on FileSystemException {
    return false;
  }
}

Future<void> _write(String path, String value) =>
    File(path).writeAsString(value);

class LinuxPanelSaving implements PanelSavingPort {
  LinuxPanelSaving({
    this.basePath = '/sys/class/drm',
    PanelListEntries? listEntries,
    PanelCanWrite? canWrite,
    PanelWriteFile? writeFile,
  }) : _entries = listEntries ?? _list,
       _writable = canWrite ?? _canWrite,
       _writeFile = writeFile ?? _write;

  /// EBUSY: a compositor (KWin, on the desktop) set the level itself through the
  /// display connector. amdgpu then refuses the attribute until a restart.
  static const _busy = 16;

  static final _builtInPanel = RegExp(r'^card\d+-eDP-\d+$');

  final String basePath;
  final PanelListEntries _entries;
  final PanelCanWrite _writable;
  final PanelWriteFile _writeFile;

  late final Future<String?> _path = _find();

  Future<String?> _find() async {
    try {
      for (final entry in await _entries(basePath)) {
        if (!_builtInPanel.hasMatch(entry)) continue;
        final path = p.join(basePath, entry, 'amdgpu', 'panel_power_savings');
        if (await _writable(path)) return path;
        // Same answer without the hardware: the file is not there either.
        Log.battery.info(
          'panel saving: $path absent or read-only (udev rule not installed?)',
        );
      }
    } on Object catch (e) {
      Log.battery.warning('panel saving: panel not found', e);
    }
    return null;
  }

  @override
  Future<bool> isSupported() async => await _path != null;

  @override
  Future<void> setLevel(int level) async {
    final path = await _path;
    if (path == null) {
      throw const PanelSavingException('Not available on this machine');
    }
    final value = level.clamp(0, PanelSavingPort.maxLevel);
    try {
      await _writeFile(path, '$value');
      Log.battery.info('panel saving: level $value');
    } on Object catch (e) {
      Log.battery.warning('panel saving: level $value refused', e);
      if (e is FileSystemException && e.osError?.errorCode == _busy) {
        throw const PanelSavingException(
          'Panel saving is held by the desktop: restart the console',
        );
      }
      throw const PanelSavingException('Could not change the panel saving');
    }
  }
}
