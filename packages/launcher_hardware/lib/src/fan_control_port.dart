// Contract for reading and controlling system cooling fan(s).
//
// Nothing above this layer knows about sysfs `hwmon`, `pwm`, or WMI paths.
// Platform selection happens once in `providers/fan_control_providers.dart`.

import 'package:meta/meta.dart';

/// Failure when reading or writing fan control settings.
class FanControlException implements Exception {
  const FanControlException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Control mode of a system fan.
enum FanMode {
  /// Firmware / EC automatic curve.
  auto,

  /// Fixed manual speed (target RPM or PWM duty).
  manual,
}

/// Snapshot of a single fan channel.
@immutable
class FanReading {
  const FanReading({
    required this.id,
    required this.rpm,
    this.mode = FanMode.auto,
    this.targetRpm,
    this.controllable = false,
  });

  /// Stable identifier within the backend (e.g. `fan1`).
  final String id;

  /// Current measured speed in RPM.
  final int rpm;

  /// Current control mode (`auto` unless manual control is active).
  final FanMode mode;

  /// Active target RPM when [mode] is [FanMode.manual], or null in auto mode.
  final int? targetRpm;

  /// Whether this channel supports writing a manual target or returning to
  /// automatic mode.
  final bool controllable;

  @override
  bool operator ==(Object other) =>
      other is FanReading &&
      other.id == id &&
      other.rpm == rpm &&
      other.mode == mode &&
      other.targetRpm == targetRpm &&
      other.controllable == controllable;

  @override
  int get hashCode => Object.hash(id, rpm, mode, targetRpm, controllable);
}

/// Contract for modular fan telemetry & control backends (hwmon, WMI, EC).
abstract interface class FanControlPort {
  /// Reads all detected fan channels (empty when none are exposed).
  Future<List<FanReading>> readFans();

  /// Returns whether at least one controllable fan channel is available.
  Future<bool> isControllable();

  /// Sets a manual target RPM on [fanId] (defaults to the primary controllable
  /// fan when null). Throws [FanControlException] on failure.
  Future<void> setTargetRpm(int rpm, {String? fanId});

  /// Restores automatic firmware fan control on [fanId] (defaults to the
  /// primary controllable fan when null).
  Future<void> setAuto({String? fanId});

  Future<void> dispose();
}

/// Inert backend for platforms or machines without fan control support.
class UnsupportedFanControl implements FanControlPort {
  const UnsupportedFanControl();

  @override
  Future<List<FanReading>> readFans() async => const [];

  @override
  Future<bool> isControllable() async => false;

  @override
  Future<void> setTargetRpm(int rpm, {String? fanId}) async {
    throw const FanControlException('Fan control is not supported');
  }

  @override
  Future<void> setAuto({String? fanId}) async {}

  @override
  Future<void> dispose() async {}
}
