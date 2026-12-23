// Contract for CPU energy performance preference (EPP / amd_pstate_epp).
//
// Nothing above this layer knows about sysfs paths or CPU directories.
// Platform selection happens once in `providers/epp_providers.dart`.

/// Failure when reading or writing the CPU EPP preference.
class EppException implements Exception {
  const EppException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Controls the CPU Energy Performance Preference across online cores.
abstract interface class EppPort {
  /// False when the host exposes no controllable EPP attribute.
  bool isAvailable();

  /// Lists the preference names allowed by the host driver.
  /// Throws [EppException] on read failure.
  Future<List<String>> availablePreferences();

  /// Reads the current preference name, or null when unavailable.
  /// Throws [EppException] on read failure.
  Future<String?> read();

  /// Sets the preference on all CPU cores.
  /// Rejects values not present in [availablePreferences].
  /// Throws [EppException] on validation or write failure.
  Future<void> setPreference(String pref);

  Future<void> dispose();
}

/// Inert backend for platforms or machines without EPP support.
class UnsupportedEpp implements EppPort {
  const UnsupportedEpp();

  @override
  bool isAvailable() => false;

  @override
  Future<List<String>> availablePreferences() async => const [];

  @override
  Future<String?> read() async => null;

  @override
  Future<void> setPreference(String pref) async {}

  @override
  Future<void> dispose() async {}
}
