// Automatic AC vs Battery performance profile controller.
//
// Listens to the machine battery stream and the AC/Battery profile settings,
// applies or clears the transient profile on `PerfProfileApplier`, and respects
// manual overrides until the power source (`pluggedIn`) changes.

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
  bool? _lastPluggedIn;

  @override
  PowerSourceProfileState build() {
    final applier = ref.read(perfProfileApplierProvider);
    void onOverride() {
      if (!ref.mounted) return;
      final current = state;
      if (current is PowerSourceProfileActive) {
        state = PowerSourceProfileOverriddenUntilChange(
          pluggedIn: current.pluggedIn,
        );
      }
    }

    applier.onPowerSourceManualOverride = onOverride;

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

    ref.onDispose(() {
      sub.cancel();
      if (identical(applier.onPowerSourceManualOverride, onOverride)) {
        applier.onPowerSourceManualOverride = null;
      }
    });

    return const PowerSourceProfileInactive();
  }

  void _evaluate() {
    final settings = ref.read(settingsProvider);
    final applier = ref.read(perfProfileApplierProvider);
    final status = _lastStatus;

    if (!settings.powerProfile.enabled) {
      _lastPluggedIn = status?.pluggedIn;
      final wasActive = state is PowerSourceProfileActive;
      state = const PowerSourceProfileInactive();
      if (wasActive) {
        unawaited(applier.clearPowerSourceProfile());
      }
      return;
    }

    if (status == null) return;

    final pluggedIn = status.pluggedIn;
    final transition = _lastPluggedIn != null && _lastPluggedIn != pluggedIn;
    _lastPluggedIn = pluggedIn;

    if (state is PowerSourceProfileOverriddenUntilChange && !transition) {
      return;
    }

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
        tdpWatts: target.tdpWatts,
        refreshRate: target.refreshRate,
      ),
    );
  }
}
