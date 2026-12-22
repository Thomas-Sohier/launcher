// Own battery, Riverpod-wrapped: status bar indicator and charge limit.
//
// The only place that knows which battery backends exist. Adding a target:
// `<os>_battery.dart` implementing `BatteryPort`, one branch below.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/application/charge_limit_port.dart';
import 'package:switch_launcher/src/features/battery/application/linux_battery.dart';
import 'package:switch_launcher/src/features/battery/application/linux_charge_limit.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/models/charge_limit.dart';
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

ChargeLimitPort platformChargeLimit() {
  if (Platform.isLinux) return LinuxChargeLimit();
  return const UnsupportedChargeLimit();
}

/// Factory of the default backend; `test/flutter_test_config.dart` swaps it.
ChargeLimitPort Function() createChargeLimitPort = platformChargeLimit;

final chargeLimitPortProvider = Provider<ChargeLimitPort>((ref) {
  final port = createChargeLimitPort();
  ref.onDispose(port.dispose);
  return port;
});

/// The limit as last read; unsupported, so not shown, before the first
/// reading.
final chargeLimitProvider = NotifierProvider<ChargeLimitNotifier, ChargeLimit>(
  ChargeLimitNotifier.new,
);

class ChargeLimitNotifier extends Notifier<ChargeLimit> {
  /// Only the latest reading counts.
  int _reading = 0;
  bool _writing = false;

  @override
  ChargeLimit build() {
    unawaited(_read(ref.watch(chargeLimitPortProvider)));
    return ChargeLimit.unsupported;
  }

  /// Reads the machine again: the desktop may have changed it meanwhile.
  Future<void> refresh() => _read(ref.read(chargeLimitPortProvider));

  /// Flips the limit and returns whether it is now on; null when a change is
  /// already under way. Throws a [ChargeLimitException].
  Future<bool?> toggle() async {
    if (_writing) return null;
    _writing = true;
    final port = ref.read(chargeLimitPortProvider);
    final enabled = state != ChargeLimit.on;
    try {
      await port.setEnabled(enabled: enabled);
      return enabled;
    } finally {
      _writing = false;
      if (ref.mounted) await _read(port);
    }
  }

  Future<void> _read(ChargeLimitPort port) async {
    final reading = ++_reading;
    final limit = await port.read();
    if (!ref.mounted || reading != _reading) return;
    state = limit;
  }
}
