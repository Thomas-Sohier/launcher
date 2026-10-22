// Controller batteries of the status bar, Riverpod-wrapped.
//
// This is the *only* place that knows which battery backends exist. Adding a
// target: `<os>_controller_battery.dart` implementing `ControllerBatteryPort`,
// one branch below, its test on a fake tree.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/application/linux_controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';

ControllerBatteryPort platformControllerBattery() {
  if (Platform.isLinux) return LinuxControllerBattery();
  return const UnsupportedControllerBattery();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it
/// so widget tests never read the developer's controllers.
ControllerBatteryPort Function() createControllerBatteryPort =
    platformControllerBattery;

final controllerBatteryPortProvider = Provider<ControllerBatteryPort>(
  (_) => createControllerBatteryPort(),
);

final controllerBatteriesProvider =
    NotifierProvider<ControllerBatteriesNotifier, List<ControllerBattery>>(
      ControllerBatteriesNotifier.new,
    );

/// Follows [ControllerBatteryPort] while the status bar listens.
class ControllerBatteriesNotifier extends Notifier<List<ControllerBattery>> {
  @override
  List<ControllerBattery> build() {
    final subscription = ref
        .watch(controllerBatteryPortProvider)
        .watch()
        .listen((next) => state = next);
    ref.onDispose(subscription.cancel);
    return const [];
  }
}
