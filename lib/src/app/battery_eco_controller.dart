// Automatic Battery Eco Max mode controller.
//
// Listens to the machine battery stream and the eco settings, applies or
// clears the transient eco cap on `PerfProfileApplier`, handles hysteresis
// (+3 %), manual override until charge/recovery, and notifies the player.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/in_game_notice.dart';
import 'package:switch_launcher/src/features/battery/models/battery_eco_state.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Hysteresis added above `eco.thresholdPercent` before deactivating eco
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

    final sub = ref.read(batteryPortProvider).watch().listen(
      (status) {
        _lastStatus = status;
        if (ref.mounted) _evaluate();
      },
      onError: (Object e) =>
          Log.battery.warning('eco: battery not followed', e),
    );

    ref.listen(settingsProvider.select((s) => s.eco), (_, _) => _evaluate());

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

    if (!settings.eco.enabled) {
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
        settings.eco.thresholdPercent + batteryEcoHysteresisPercent;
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
      tdpWatts: settings.eco.tdpWatts,
      fpsLimit: settings.eco.fpsLimit,
      refreshRate: batteryEcoRefreshRate,
    );

    if (!status.pluggedIn && status.percent <= settings.eco.thresholdPercent) {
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
    ref.read(inGameNoticeProvider).show((
      message: message,
      percent: percent,
      critical: false,
      severity: ToastSeverity.info,
      topic: 'eco',
    ));
  }
}
