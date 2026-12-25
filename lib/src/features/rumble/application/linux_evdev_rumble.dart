// Linux evdev EV_FF / FF_GAIN rumble intensity helper for external
// Bluetooth/USB controllers.
//
// Writes a 64-bit `struct input_event` with type `EV_FF` (0x15) and code
// `FF_GAIN` (0x60) to every `/dev/input/event*` node advertising `FF_GAIN` in
// `/sys/class/input/event*/device/capabilities/ff`.

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

const int evFf = 0x15;
const int ffGain = 0x60;
const int ffMaxGain = 0xFFFF;

const int _inputEventSize64 = 24;
const int _bitsPerWord64 = 64;
const int _ffGainWordIndex = ffGain ~/ _bitsPerWord64;
const int _ffGainBitInWord = ffGain % _bitsPerWord64;
final _hexWordPattern = RegExp(r'^[0-9a-fA-F]+$');

typedef EvdevHasDevices = bool Function(String sysInputDir);
typedef EvdevListEventNodes = Future<List<String>> Function(String sysInputDir);
typedef EvdevReadCapability = Future<String?> Function(String path);
typedef EvdevWriteEvent = Future<void> Function(String path, Uint8List bytes);

/// Maps a user-facing [RumbleIntensity] to a Linux `FF_GAIN` value (0..0xFFFF).
int rumbleIntensityToFfGain(RumbleIntensity intensity) => switch (intensity) {
  RumbleIntensity.off => 0,
  RumbleIntensity.low => 0x4000,
  RumbleIntensity.medium => 0x8000,
  RumbleIntensity.high => ffMaxGain,
};

/// Encodes a 24-byte 64-bit little-endian Linux `struct input_event` for
/// `EV_FF` / `FF_GAIN`.
Uint8List encodeFfGainEvent(RumbleIntensity intensity) {
  final bytes = Uint8List(_inputEventSize64);
  final view = ByteData.sublistView(bytes);
  // Bytes 0..15: struct timeval (zeroed).
  view.setUint16(16, evFf, Endian.little);
  view.setUint16(18, ffGain, Endian.little);
  view.setInt32(20, rumbleIntensityToFfGain(intensity), Endian.little);
  return bytes;
}

/// Checks whether a Linux sysfs `capabilities/ff` hex bitmask has bit [ffGain]
/// (`0x60`) set.
///
/// The bitmask is formatted as space-separated unsigned 64-bit hex words,
/// most-significant word first. Returns `false` for empty or malformed inputs.
bool hasFfGainCapability(String ffHex) {
  final trimmed = ffHex.trim();
  if (trimmed.isEmpty) return false;
  final words = trimmed.split(RegExp(r'\s+'));
  for (final word in words) {
    if (!_hexWordPattern.hasMatch(word)) return false;
  }
  if (_ffGainWordIndex >= words.length) return false;
  final target = BigInt.tryParse(
    words[words.length - 1 - _ffGainWordIndex],
    radix: 16,
  );
  if (target == null) return false;
  return (target & (BigInt.one << _ffGainBitInWord)) != BigInt.zero;
}

bool _defaultHasDevices(String sysInputDir) {
  final dir = Directory(sysInputDir);
  if (!dir.existsSync()) return false;
  try {
    for (final entity in dir.listSync(followLinks: false)) {
      final name = p.basename(entity.path);
      if (!name.startsWith('event')) continue;
      final capFile = File(
        p.join(sysInputDir, name, 'device', 'capabilities', 'ff'),
      );
      if (!capFile.existsSync()) continue;
      try {
        if (hasFfGainCapability(capFile.readAsStringSync())) return true;
      } on FileSystemException {
        continue;
      }
    }
  } on FileSystemException {
    return false;
  }
  return false;
}

Future<List<String>> _defaultListEventNodes(String sysInputDir) async {
  final dir = Directory(sysInputDir);
  if (!await dir.exists()) return const [];
  final nodes = <String>[];
  await for (final entity in dir.list(followLinks: false)) {
    final name = p.basename(entity.path);
    if (name.startsWith('event')) {
      nodes.add(name);
    }
  }
  nodes.sort();
  return nodes;
}

Future<String?> _defaultReadCapability(String path) async {
  try {
    return await File(path).readAsString();
  } on FileSystemException {
    return null;
  }
}

Future<void> _defaultWriteEvent(String path, Uint8List bytes) async {
  final file = await File(path).open(mode: FileMode.writeOnly);
  try {
    await file.writeFrom(bytes);
  } finally {
    await file.close();
  }
}

/// Applies rumble gain to external Linux evdev controllers exposing `FF_GAIN`.
class LinuxEvdevRumble {
  LinuxEvdevRumble({
    this.sysInputDir = defaultSysInputDir,
    this.devInputDir = defaultDevInputDir,
    EvdevHasDevices? hasDevices,
    EvdevListEventNodes? listEventNodes,
    EvdevReadCapability? readCapability,
    EvdevWriteEvent? writeEvent,
  }) : _hasDevices =
           hasDevices ??
           (listEventNodes == null ? _defaultHasDevices : (_) => false),
       _listEventNodes = listEventNodes ?? _defaultListEventNodes,
       _readCapability = readCapability ?? _defaultReadCapability,
       _writeEvent = writeEvent ?? _defaultWriteEvent;

  static const defaultSysInputDir = '/sys/class/input';
  static const defaultDevInputDir = '/dev/input';

  final String sysInputDir;
  final String devInputDir;
  final EvdevHasDevices _hasDevices;
  final EvdevListEventNodes _listEventNodes;
  final EvdevReadCapability _readCapability;
  final EvdevWriteEvent _writeEvent;

  /// True when at least one `event*` node advertises `FF_GAIN`.
  bool hasDevices() {
    try {
      return _hasDevices(sysInputDir);
    } on FileSystemException catch (e) {
      Log.app.warning('rumble: could not scan evdev nodes in $sysInputDir', e);
      return false;
    }
  }

  /// Writes `EV_FF` / `FF_GAIN` for [intensity] to every `event*` node
  /// advertising `FF_GAIN`, returning the number of devices updated.
  Future<int> setGain(RumbleIntensity intensity) async {
    final List<String> nodes;
    try {
      nodes = await _listEventNodes(sysInputDir);
    } on FileSystemException catch (e) {
      Log.app.warning('rumble: could not list evdev nodes in $sysInputDir', e);
      return 0;
    }

    final payload = encodeFfGainEvent(intensity);
    var updated = 0;
    for (final node in nodes) {
      if (!node.startsWith('event')) continue;
      final capPath = p.join(sysInputDir, node, 'device', 'capabilities', 'ff');
      final capability = await _readCapability(capPath);
      if (capability == null || !hasFfGainCapability(capability)) continue;

      final devPath = p.join(devInputDir, node);
      try {
        await _writeEvent(devPath, payload);
        updated++;
      } on FileSystemException catch (e) {
        if (e.osError?.errorCode == 13) {
          Log.app.fine(
            'rumble: skipping $devPath (permission denied, likely hidden by InputPlumber)',
          );
        } else {
          Log.app.warning('rumble: failed writing FF_GAIN to $devPath', e);
        }
      }
    }
    return updated;
  }
}

/// Combines a primary [RumblePort] with external [LinuxEvdevRumble] devices.
///
/// Errors from [primary] propagate; errors from [external] are logged and
/// swallowed so external device issues never disrupt built-in rumble.
class CompositeRumble implements RumblePort {
  CompositeRumble({required this.primary, required this.external});

  final RumblePort primary;
  final LinuxEvdevRumble external;

  @override
  bool isAvailable() => primary.isAvailable() || external.hasDevices();

  @override
  Future<RumbleIntensity?> read() => primary.read();

  @override
  Future<void> setIntensity(RumbleIntensity intensity) async {
    if (primary.isAvailable()) {
      await primary.setIntensity(intensity);
    }
    try {
      await external.setGain(intensity);
    } on Object catch (e) {
      Log.app.warning('rumble: external evdev update failed', e);
    }
  }

  @override
  Future<void> dispose() => primary.dispose();
}
