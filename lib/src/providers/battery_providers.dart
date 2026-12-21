// Own-battery indicator of the status bar, Riverpod-wrapped.
//
// The only place that knows which battery backends exist. Adding a target:
// `<os>_battery.dart` implementing `BatteryPort`, one branch below.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/application/linux_battery.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/providers/stream_notifier.dart';

BatteryPort platformBattery() {
  if (Platform.isLinux) return LinuxBattery();
  return const UnsupportedBattery();
}

/// Factory of the default backend; `test/flutter_test_config.dart` swaps it.
BatteryPort Function() createBatteryPort = platformBattery;

final batteryPortProvider = Provider<BatteryPort>((ref) {
  final port = createBatteryPort();
  ref.onDispose(port.dispose);
  return port;
});

final batteryStatusProvider =
    NotifierProvider.autoDispose<BatteryStatusNotifier, BatteryStatus?>(
      BatteryStatusNotifier.new,
    );

class BatteryStatusNotifier extends StreamFollowingNotifier<BatteryStatus?> {
  @override
  Stream<BatteryStatus?> Function() get source =>
      ref.watch(batteryPortProvider).watch;

  @override
  BatteryStatus? get initial => null;
}
