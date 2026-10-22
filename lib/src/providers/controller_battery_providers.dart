// Controller batteries of the status bar, Riverpod-wrapped.
//
// This is the *only* place that knows which battery backends exist. Adding a
// target: `<os>_controller_battery.dart` implementing `ControllerBatteryPort`,
// one branch below, its test on a fake tree.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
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

/// Batteries change slowly; a controller switched on shows within this.
const controllerBatteryPollInterval = Duration(seconds: 15);

final controllerBatteriesProvider =
    NotifierProvider<ControllerBatteriesNotifier, List<ControllerBattery>>(
      ControllerBatteriesNotifier.new,
    );

/// Polls [ControllerBatteryPort] while the status bar listens.
class ControllerBatteriesNotifier extends Notifier<List<ControllerBattery>> {
  @override
  List<ControllerBattery> build() {
    final port = ref.watch(controllerBatteryPortProvider);
    // The fallback always answers the same: nothing to poll.
    if (port is UnsupportedControllerBattery) return const [];
    final timer = Timer.periodic(
      controllerBatteryPollInterval,
      (_) => _refresh(port),
    );
    ref.onDispose(timer.cancel);
    _refresh(port);
    return const [];
  }

  Future<void> _refresh(ControllerBatteryPort port) async {
    final next = await port.batteries();
    if (ref.mounted && !listEquals(next, state)) state = next;
  }
}
