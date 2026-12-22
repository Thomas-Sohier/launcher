// Contract of the battery charge limit: stopping before 100 % to spare the
// battery. The machine sets the level; it can only be turned on or off.
//
// Platform backends live next to this file, selected in
// `providers/battery_providers.dart` (AGENTS.md §Portabilité).

import 'package:switch_launcher/src/features/battery/models/charge_limit.dart';

abstract interface class ChargeLimitPort {
  /// What the machine applies right now. Never fails: a machine that cannot
  /// tell is [ChargeLimit.unsupported].
  Future<ChargeLimit> read();

  /// Turns the limit on or off, and returns once the machine applies it.
  /// Throws a [ChargeLimitException] otherwise.
  Future<void> setEnabled({required bool enabled});

  /// Releases what the backend opened.
  Future<void> dispose();
}

/// [message] is an AppStrings key.
class ChargeLimitException implements Exception {
  const ChargeLimitException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Platforms without a backend: the setting is not shown.
class UnsupportedChargeLimit implements ChargeLimitPort {
  const UnsupportedChargeLimit();

  @override
  Future<ChargeLimit> read() async => ChargeLimit.unsupported;

  @override
  Future<void> setEnabled({required bool enabled}) async =>
      throw const ChargeLimitException(
        'The charge limit is not available on this machine',
      );

  @override
  Future<void> dispose() async {}
}
