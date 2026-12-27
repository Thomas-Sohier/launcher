// Automatic AC vs Battery performance profile controller.
//
// Listens to the machine battery stream and the AC/Battery profile settings,
// and applies or clears the transient profile on `PerfProfileApplier`, which
// leaves alone the fields the player sets by hand in a game.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/models/power_source_profile_state.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

final powerSourceProfileStateProvider =
    NotifierProvider<PowerSourceProfileNotifier, PowerSourceProfileState>(
      PowerSourceProfileNotifier.new,
    );

class PowerSourceProfileNotifier extends Notifier<PowerSourceProfileState> {
  BatteryStatus? _lastStatus;

  @override
  PowerSourceProfileState build() {
    final sub = ref.read(batteryPortProvider).watch().listen(
      (status) {
        _lastStatus = status;
        if (ref.mounted) _evaluate();
      },
      onError: (Object e) =>
          Log.battery.warning('power source: battery not followed', e),
    );

    ref.listen(
      settingsProvider.select((s) => s.powerProfile),
      (_, _) => _evaluate(),
    );

    ref.onDispose(sub.cancel);

    return const PowerSourceProfileInactive();
  }

  void _evaluate() {
    final settings = ref.read(settingsProvider);
    final applier = ref.read(perfProfileApplierProvider);
    final status = _lastStatus;

    if (!settings.powerProfile.enabled) {
      final wasActive = state is PowerSourceProfileActive;
      state = const PowerSourceProfileInactive();
      if (wasActive) {
        unawaited(applier.clearPowerSourceProfile());
      }
      return;
    }

    if (status == null) return;

    final pluggedIn = status.pluggedIn;
    final target = PowerSourceProfileActive(
      pluggedIn: pluggedIn,
      tdpWatts: pluggedIn
          ? settings.powerProfile.acTdpWatts
          : settings.powerProfile.batteryTdpWatts,
      refreshRate: pluggedIn
          ? settings.powerProfile.acRefreshRate
          : settings.powerProfile.batteryRefreshRate,
    );

    if (state == target) return;
    state = target;
    unawaited(
      applier.applyPowerSourceProfile(
        pluggedIn: target.pluggedIn,
        tdpWatts: target.tdpWatts,
        refreshRate: target.refreshRate,
      ),
    );
  }
}
