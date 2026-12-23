// Automatic Battery Eco Max mode controller.
//
// Listens to the machine battery stream and the eco settings, applies or
// clears the transient eco cap on `PerfProfileApplier`, handles hysteresis
// (+3 %), manual override until charge/recovery, and notifies the player.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/battery/models/battery_eco_state.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/osd_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Hysteresis added above `batteryEcoThresholdPercent` before deactivating eco
/// mode while still discharging.
const batteryEcoHysteresisPercent = 3;

/// Default refresh rate cap in automatic eco mode.
const batteryEcoRefreshRate = 60;

final batteryEcoStateProvider =
    NotifierProvider<BatteryEcoNotifier, BatteryEcoState>(
      BatteryEcoNotifier.new,
    );

class BatteryEcoNotifier extends Notifier<BatteryEcoState> {
  BatteryStatus? _lastStatus;

  @override
  BatteryEcoState build() {
    final applier = ref.read(perfProfileApplierProvider);
    void onOverride() {
      if (!ref.mounted) return;
      if (state is BatteryEcoActive) {
        state = const BatteryEcoOverriddenUntilCharge();
      }
    }

    applier.onEcoManualOverride = onOverride;

    final sub = ref.read(batteryPortProvider).watch().listen((status) {
      _lastStatus = status;
      if (ref.mounted) _evaluate();
    }, onError: (Object _) {});

    ref.listen(
      settingsProvider.select(
        (s) => (
          s.batteryEcoEnabled,
          s.batteryEcoThresholdPercent,
          s.batteryEcoTdpWatts,
          s.batteryEcoFpsLimit,
        ),
      ),
      (_, _) => _evaluate(),
    );

    ref.onDispose(() {
      sub.cancel();
      if (identical(applier.onEcoManualOverride, onOverride)) {
        applier.onEcoManualOverride = null;
      }
    });

    return const BatteryEcoInactive();
  }

  void _evaluate() {
    final settings = ref.read(settingsProvider);
    final applier = ref.read(perfProfileApplierProvider);
    final status = _lastStatus;

    if (!settings.batteryEcoEnabled) {
      final wasActive = state is BatteryEcoActive;
      state = const BatteryEcoInactive();
      if (wasActive) {
        unawaited(applier.clearEcoCap());
        _notifyOff(percent: status?.percent ?? 0);
      }
      return;
    }

    if (status == null) return;

    final deactivateAt =
        settings.batteryEcoThresholdPercent + batteryEcoHysteresisPercent;
    if (status.pluggedIn || status.percent >= deactivateAt) {
      final wasActive = state is BatteryEcoActive;
      state = const BatteryEcoInactive();
      if (wasActive) {
        unawaited(applier.clearEcoCap());
        _notifyOff(percent: status.percent);
      }
      return;
    }

    final target = BatteryEcoActive(
      tdpWatts: settings.batteryEcoTdpWatts,
      fpsLimit: settings.batteryEcoFpsLimit,
      refreshRate: batteryEcoRefreshRate,
    );

    if (!status.pluggedIn &&
        status.percent <= settings.batteryEcoThresholdPercent) {
      if (state is BatteryEcoOverriddenUntilCharge) return;
      if (state == target) return;
      final wasActive = state is BatteryEcoActive;
      state = target;
      unawaited(
        applier.applyEcoCap(
          tdpWatts: target.tdpWatts,
          fpsLimit: target.fpsLimit,
          refreshRate: target.refreshRate,
        ),
      );
      if (!wasActive && ref.read(applicationOnScreenProvider)) {
        _notifyOn(target, percent: status.percent);
      }
      return;
    }

    // Inside hysteresis band: keep active cap updated if settings changed.
    if (state is BatteryEcoActive && state != target) {
      state = target;
      unawaited(
        applier.applyEcoCap(
          tdpWatts: target.tdpWatts,
          fpsLimit: target.fpsLimit,
          refreshRate: target.refreshRate,
        ),
      );
    }
  }

  void _notifyOn(BatteryEcoActive target, {required int percent}) {
    final message = ref
        .read(stringsProvider)
        .ecoModeOn(target.tdpWatts, target.fpsLimit);
    _notify(message, percent: percent);
  }

  void _notifyOff({required int percent}) {
    final message = ref.read(stringsProvider).text('Eco mode off');
    _notify(message, percent: percent);
  }

  void _notify(String message, {required int percent}) {
    final inGame =
        ref.read(applicationOnScreenProvider) &&
        ref.read(modalProvider) is! QuickMenuState;
    if (inGame) {
      final osd = ref.read(nativeOsdPortProvider);
      if (osd.isAvailable) {
        unawaited(
          osd
              .showBatteryAlert(message, percent: percent, critical: false)
              .then((shown) {
                if (!shown && ref.mounted) {
                  ref.read(toastProvider.notifier).show(message);
                }
              })
              .catchError((Object _) {
                if (ref.mounted) {
                  ref.read(toastProvider.notifier).show(message);
                }
              }),
        );
        return;
      }
    }
    ref.read(toastProvider.notifier).show(message);
  }
}
