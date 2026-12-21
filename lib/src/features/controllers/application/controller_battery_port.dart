// Contract of the controller batteries shown in the status bar.
//
// One implementation per platform next to this file, selected in
// `providers/controller_battery_providers.dart` (AGENTS.md §Portabilité).
// Whether it is notified of changes or polls is its own business.

import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';

abstract interface class ControllerBatteryPort {
  /// Batteries of the connected controllers when listened to, then each time
  /// they change; empty when none reports one. Never fails: an unreadable
  /// device is left out.
  ///
  /// Without [periodic] the backend only follows what the system notifies and
  /// wakes on no timer of its own: for watching while a game runs.
  Stream<List<ControllerBattery>> watch({bool periodic = true});
}

/// Platforms without a backend yet: no battery is shown.
class UnsupportedControllerBattery implements ControllerBatteryPort {
  const UnsupportedControllerBattery();

  @override
  Stream<List<ControllerBattery>> watch({bool periodic = true}) =>
      Stream.value(const []);
}
