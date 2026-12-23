// Contract for controlling controller rumble / vibration intensity.
//
// Nothing above this layer knows about sysfs paths or hardware drivers.
// Platform selection happens once in `providers/rumble_providers.dart`.

/// User-facing rumble intensity persisted in `config.toml`
/// (`rumble_intensity`).
enum RumbleIntensity { off, low, medium, high }

/// Failure when reading or writing the rumble intensity hardware state.
class RumbleException implements Exception {
  const RumbleException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Controls the vibration intensity of built-in controllers.
abstract interface class RumblePort {
  /// False when the host exposes no controllable rumble intensity attribute.
  bool isAvailable();

  /// Reads the current intensity, or null when unavailable or unrecognized.
  /// Throws [RumbleException] on read failure.
  Future<RumbleIntensity?> read();

  /// Sets the rumble intensity. Throws [RumbleException] on write failure.
  Future<void> setIntensity(RumbleIntensity intensity);

  Future<void> dispose();
}

/// Inert backend for platforms or machines without rumble intensity control.
class UnsupportedRumble implements RumblePort {
  const UnsupportedRumble();

  @override
  bool isAvailable() => false;

  @override
  Future<RumbleIntensity?> read() async => null;

  @override
  Future<void> setIntensity(RumbleIntensity intensity) async {}

  @override
  Future<void> dispose() async {}
}
