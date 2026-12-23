// Contract: switch the machine's screens off and on again, without putting it
// to sleep. Distinct from [ScreenIdlePort], which only tells a desktop that
// the user is there: here nobody else blanks the screen.

/// The screens could not be switched.
class ScreenPowerException implements Exception {
  const ScreenPowerException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class ScreenPowerPort {
  /// False where the host blanks its own screens (or nothing can).
  bool get isSupported;

  /// The machine woke from sleep: a screen switched off before may still be.
  Stream<void> get onResume;

  /// Throws [ScreenPowerException].
  Future<void> setOn({required bool on});

  /// Switches only the built-in internal screen off or on.
  /// Throws [ScreenPowerException].
  // ignore: avoid_positional_boolean_parameters
  Future<void> setInternalOn(bool on);

  Future<void> dispose();
}

class UnsupportedScreenPower implements ScreenPowerPort {
  const UnsupportedScreenPower();

  @override
  bool get isSupported => false;

  @override
  Stream<void> get onResume => const Stream.empty();

  @override
  Future<void> setOn({required bool on}) async =>
      throw const ScreenPowerException('Screen power is not available');

  @override
  Future<void> setInternalOn(bool on) async =>
      throw const ScreenPowerException('Screen power is not available');

  @override
  Future<void> dispose() async {}
}
