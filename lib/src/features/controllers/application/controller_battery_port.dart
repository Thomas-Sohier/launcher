// Contract of the controller batteries shown in the status bar.
//
// One implementation per platform next to this file, selected in
// `providers/controller_battery_providers.dart` (AGENTS.md §Portabilité).

import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';

abstract interface class ControllerBatteryPort {
  /// Batteries of the connected controllers; empty when none reports one.
  /// Never throws: an unreadable device is left out.
  Future<List<ControllerBattery>> batteries();
}

/// Platforms without a backend yet: no battery is shown.
class UnsupportedControllerBattery implements ControllerBatteryPort {
  const UnsupportedControllerBattery();

  @override
  Future<List<ControllerBattery>> batteries() async => const [];
}
