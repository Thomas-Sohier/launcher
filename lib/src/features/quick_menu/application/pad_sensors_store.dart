// The player's choice for the controller sensors:
// `$XDG_STATE_HOME/switch-launcher/pad_sensors.json`.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/shared/system/state_root.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// A missing or damaged file means no choice.
abstract interface class PadSensorsStore {
  /// Replaced by an in-memory store in `test/flutter_test_config.dart`.
  static PadSensorsStore Function() createDefault = FilePadSensorsStore.new;

  Future<PadSensors> read();

  /// Throws [StoreException].
  Future<void> write(PadSensors choice);
}

class FilePadSensorsStore implements PadSensorsStore {
  FilePadSensorsStore({String? path, Map<String, String>? environment})
    : path = path ?? _defaultPath(environment ?? Platform.environment);

  final String path;

  static String _defaultPath(Map<String, String> env) =>
      p.join(launcherStateRoot(env), 'pad_sensors.json');

  @override
  Future<PadSensors> read() async {
    try {
      final raw = jsonDecode(await File(path).readAsString());
      if (raw is! Map) return PadSensors.unavailable;
      bool? flag(PadSensor sensor) => switch (raw[sensor.name]) {
        final bool on => on,
        _ => null,
      };
      return PadSensors(
        touchpad: flag(PadSensor.touchpad),
        gyroscope: flag(PadSensor.gyroscope),
      );
    } on FileSystemException {
      return PadSensors.unavailable;
    } on FormatException {
      return PadSensors.unavailable;
    }
  }

  /// Atomic: written beside, then renamed over.
  @override
  Future<void> write(PadSensors choice) async {
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      final partial = File('$path.part');
      await partial.writeAsString(
        jsonEncode({
          for (final sensor in PadSensor.values) sensor.name: ?choice[sensor],
        }),
        flush: true,
      );
      await partial.rename(path);
    } on FileSystemException catch (e) {
      throw StoreException('$path: $e');
    }
  }
}

class MemoryPadSensorsStore implements PadSensorsStore {
  MemoryPadSensorsStore([this.choice = PadSensors.unavailable]);

  PadSensors choice;

  @override
  Future<PadSensors> read() async => choice;

  @override
  Future<void> write(PadSensors choice) async => this.choice = choice;
}
