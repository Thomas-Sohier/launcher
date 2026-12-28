// The player's choice for the controller sensors:
// `$XDG_STATE_HOME/switch-launcher/pad_sensors.json`.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/shared/storage/json_state_store.dart';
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
    : _store = FileJsonStateStore(
        fileName: 'pad_sensors.json',
        path: path,
        environment: environment,
        fallback: PadSensors.unavailable,
        decode: _decode,
        encode: _encode,
      );

  final FileJsonStateStore<PadSensors> _store;

  @visibleForTesting
  String get path => _store.path;

  static PadSensors _decode(Object? raw) {
    if (raw is! Map) return PadSensors.unavailable;
    bool? flag(PadSensor sensor) => switch (raw[sensor.name]) {
      final bool on => on,
      _ => null,
    };
    return PadSensors(
      touchpad: flag(PadSensor.touchpad),
      gyroscope: flag(PadSensor.gyroscope),
    );
  }

  static Object _encode(PadSensors choice) => {
    for (final sensor in PadSensor.values) sensor.name: ?choice[sensor],
  };

  @override
  Future<PadSensors> read() => _store.read();

  /// Atomic: written beside, then renamed over.
  @override
  Future<void> write(PadSensors choice) => _store.write(choice);
}

class MemoryPadSensorsStore implements PadSensorsStore {
  MemoryPadSensorsStore([this.choice = PadSensors.unavailable]);

  PadSensors choice;

  @override
  Future<PadSensors> read() async => choice;

  @override
  Future<void> write(PadSensors choice) async => this.choice = choice;
}
