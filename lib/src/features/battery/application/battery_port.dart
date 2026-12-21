// Contract of the status bar's own-battery indicator.
//
// Platform backends live next to this file, selected in
// `providers/battery_providers.dart` (AGENTS.md §Portabilité).

import 'package:switch_launcher/src/features/battery/models/battery_status.dart';

abstract interface class BatteryPort {
  /// The current battery when listened to, then at each change. `null` means
  /// no battery (desktop, UPower missing): the indicator is hidden.
  /// Never fails.
  Stream<BatteryStatus?> watch();

  /// Releases what the backend opened.
  Future<void> dispose();
}

/// Platforms without a backend: no battery, indicator hidden.
class UnsupportedBattery implements BatteryPort {
  const UnsupportedBattery();

  @override
  Stream<BatteryStatus?> watch() => Stream.value(null);

  @override
  Future<void> dispose() async {}
}
