// Contract of the sensors built into the console's controller: touchpad and
// gyroscope. Intentions only. InputPlumber implementation:
// `inputplumber_pad_sensors.dart`, chosen in
// `providers/pad_sensors_providers.dart`.

import 'package:flutter/foundation.dart';

enum PadSensor { touchpad, gyroscope }

/// One value per sensor. From the port, null = the console has none (or it
/// cannot be read); from the store, null = the player never chose.
@immutable
class PadSensors {
  const PadSensors({this.touchpad, this.gyroscope});

  static const unavailable = PadSensors();

  final bool? touchpad;
  final bool? gyroscope;

  bool? operator [](PadSensor sensor) => switch (sensor) {
    PadSensor.touchpad => touchpad,
    PadSensor.gyroscope => gyroscope,
  };

  PadSensors having(PadSensor sensor, {required bool on}) => PadSensors(
    touchpad: sensor == PadSensor.touchpad ? on : touchpad,
    gyroscope: sensor == PadSensor.gyroscope ? on : gyroscope,
  );

  @override
  bool operator ==(Object other) =>
      other is PadSensors &&
      other.touchpad == touchpad &&
      other.gyroscope == gyroscope;

  @override
  int get hashCode => Object.hash(touchpad, gyroscope);

  @override
  String toString() => 'PadSensors(touchpad: $touchpad, gyro: $gyroscope)';
}

/// A sensor that could not be switched. [message] is a fixed English sentence
/// translated by `AppStrings.text`; the technical detail is logged.
class PadSensorsException implements Exception {
  const PadSensorsException(this.sensor, this.message);

  final PadSensor sensor;
  final String message;

  @override
  String toString() => message;
}

abstract interface class PadSensorsPort {
  /// Never throws: an unreadable sensor is null.
  Future<PadSensors> read();

  /// Whether what [sensor] reports reaches the applications. Throws
  /// [PadSensorsException].
  Future<void> set(PadSensor sensor, {required bool on});

  /// The controller came back (wake-up, service restart) and may have
  /// forgotten what was [set].
  Stream<void> get resets;

  Future<void> dispose();
}

class UnsupportedPadSensors implements PadSensorsPort {
  const UnsupportedPadSensors();

  @override
  Future<PadSensors> read() async => PadSensors.unavailable;

  @override
  Future<void> set(PadSensor sensor, {required bool on}) async =>
      throw PadSensorsException(
        sensor,
        'Controller sensors cannot be switched on this machine',
      );

  @override
  Stream<void> get resets => const Stream.empty();

  @override
  Future<void> dispose() async {}
}
