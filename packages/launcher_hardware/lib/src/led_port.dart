// Contract for controlling controller / joystick RGB ring LEDs.
//
// Nothing above this layer knows about sysfs paths or hardware drivers.
// Platform selection happens once in `providers/led_providers.dart`.

import 'package:meta/meta.dart';

/// Device-independent RGB colour (0..255 per channel).
@immutable
class LedColor {
  const LedColor({required this.red, required this.green, required this.blue});

  static const white = LedColor(red: 255, green: 255, blue: 255);

  final int red;
  final int green;
  final int blue;

  @override
  bool operator ==(Object other) =>
      other is LedColor &&
      other.red == red &&
      other.green == green &&
      other.blue == blue;

  @override
  int get hashCode => Object.hash(red, green, blue);

  @override
  String toString() => 'LedColor($red, $green, $blue)';
}

/// Failure when reading or writing the LED hardware state.
class LedException implements Exception {
  const LedException(this.message, {this.deviceUnavailable = false});

  final String message;

  /// True when the LED device disappeared mid-write (e.g. USB reconnect after
  /// suspend). Callers may treat this as transient instead of alerting the user.
  final bool deviceUnavailable;

  @override
  String toString() => message;
}

/// Controls the RGB joystick ring LEDs of the host device.
abstract interface class LedPort {
  /// False when the host exposes no controllable joystick ring LEDs.
  Future<bool> isSupported();

  /// Turns the LEDs off. Throws [LedException] on write failure.
  Future<void> setOff();

  /// Sets a solid colour with [brightnessPercent] clamped to 0..100.
  /// Throws [LedException] on write failure.
  Future<void> setColor(LedColor color, {int brightnessPercent = 20});

  Future<void> dispose();
}

/// Inert backend for platforms or machines without joystick ring LEDs.
class UnsupportedLed implements LedPort {
  const UnsupportedLed();

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<void> setOff() async {}

  @override
  Future<void> setColor(LedColor color, {int brightnessPercent = 20}) async {}

  @override
  Future<void> dispose() async {}
}
