// Automatic Battery Eco Max mode controller.
//
// Listens to the machine battery stream and the eco settings, applies or
// clears the transient eco cap on `PerfProfileApplier` (which leaves alone the
// fields the player sets by hand in a game), lowers the brightness, handles
// hysteresis (+3 %) and notifies the player.

import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/in_game_notice.dart';
import 'package:switch_launcher/src/features/battery/models/battery_eco_state.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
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

  Future<void> _lightQueue = Future.value();

  /// The brightness to give back, and the one eco mode applied.
  ({double player, double applied})? _lowered;

  @override
  BatteryEcoState build() {
    final sub = ref.read(batteryPortProvider).watch().listen(
      (status) {
        _lastStatus = status;
        if (ref.mounted) _evaluate();
      },
      onError: (Object e) =>
          Log.battery.warning('eco: battery not followed', e),
    );

    ref.listen(settingsProvider.select((s) => s.eco), (_, _) => _evaluate());

    ref.onDispose(sub.cancel);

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
        _giveBrightnessBack();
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
        _giveBrightnessBack();
        _notifyOff(percent: status.percent);
      }
      return;
    }

    final target = BatteryEcoActive(
      tdpWatts: settings.eco.tdpWatts,
      fpsLimit: settings.eco.fpsLimit,
      refreshRate: batteryEcoRefreshRate,
    );

    final brightness = settings.eco.brightnessPercent;
    if (!status.pluggedIn && status.percent <= settings.eco.thresholdPercent) {
      if (state is! BatteryEcoActive || brightness != _brightnessCap) {
        _lowerBrightness(brightness);
      }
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
    if (state is! BatteryEcoActive) return;
    if (brightness != _brightnessCap) _lowerBrightness(brightness);
    if (state != target) {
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

  int? _brightnessCap;

  /// One brightness operation at a time. The brightness is a bonus: a failure
  /// is only logged.
  void _onBrightness(Future<void> Function(QuickSettingsPort port) job) {
    final port = ref.read(quickSettingsPortProvider);
    _lightQueue = _lightQueue.then((_) async {
      try {
        await job(port);
      } on Object catch (e) {
        Log.battery.warning('eco: brightness not changed', e);
      }
    });
  }

  void _lowerBrightness(int percent) {
    _brightnessCap = percent;
    _onBrightness((port) async {
      final before = await _playerBrightness(port);
      if (before == null) return;
      final wanted = min(before, percent / 100);
      if (wanted == before && _lowered == null) return;
      await port.setBrightness(wanted);
      _lowered = wanted == before
          ? null
          : (player: before, applied: await port.readBrightness() ?? wanted);
    });
  }

  void _giveBrightnessBack() {
    _brightnessCap = null;
    _onBrightness((port) async {
      if (_lowered == null) return;
      final before = await _playerBrightness(port);
      final changedMeanwhile = _lowered == null;
      _lowered = null;
      if (before != null && !changedMeanwhile) await port.setBrightness(before);
    });
  }

  /// What the player set: the brightness before eco mode, unless they moved it
  /// since.
  Future<double?> _playerBrightness(QuickSettingsPort port) async {
    final current = await port.readBrightness();
    final lowered = _lowered;
    if (current == null || lowered == null) return current;
    if ((current - lowered.applied).abs() < .02) return lowered.player;
    _lowered = null;
    return current;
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
