// What the Performance tab says of the battery: how long it lasts under the
// power limit shown, and what would make it last longer.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/game_tuner.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/energy_advice.dart';
import 'package:switch_launcher/src/features/energy/models/energy_forecast.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/features/energy/models/game_tuning.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

/// Next to the power limit: `≈ 14 W · 2 h 10 remaining`. Null before a first
/// measure.
final quickForecastProvider = Provider.autoDispose.family<String?, AppStrings>((
  ref,
  strings,
) {
  final tdp = ref.watch(quickSettingsProvider.select((s) => s.tdp?.current));
  if (tdp == null) return null;
  final log = ref.watch(energyLogProvider).value ?? const {};
  final (:capacity, :percent) = ref.watch(
    batteryStatusProvider.select(
      (battery) => (
        capacity: battery?.fullWattHours,
        percent: battery == null || battery.pluggedIn ? null : battery.percent,
      ),
    ),
  );
  final forecast = EnergyForecast.from(
    log,
    game: ref.watch(perfMenuProvider.select((p) => p.appId)),
    fullWattHours: capacity,
  );
  final watts = forecast.wattsAt(tdp);
  if (watts == null) return null;
  return strings.batteryForecast(
    watts,
    left: percent == null ? null : forecast.lifeAt(tdp, percent: percent),
    fullCharge: forecast.lifeAt(tdp),
  );
});

/// Empty from the home, plugged in, and while nothing is worth saying.
final quickAdviceProvider = Provider.autoDispose<ValueList<EnergyAdvice>>((
  ref,
) {
  final (:appId, :display) = ref.watch(
    perfMenuProvider.select((p) => (appId: p.appId, display: p.display)),
  );
  if (appId == null) return ValueList(const []);
  final (:tdp, :brightness) = ref.watch(
    quickSettingsProvider.select((s) => (tdp: s.tdp, brightness: s.brightness)),
  );
  final fps = display.fpsLimit;
  final measured = ref.watch(
    energyLogProvider.select(
      (log) =>
          log.value?[appId]?.samples[EnergyKey(
            tdpWatts: tdp?.current,
            fpsLimit: fps == 0 ? null : fps,
          )],
    ),
  );
  final tuned = ref.watch(
    gameTunerProvider.select(
      (tuning) => switch (tuning) {
        TuningIdle() => false,
        TuningRunning() => true,
        TuningDone(:final gameId, :final watts) =>
          gameId == appId && watts == tdp?.current,
      },
    ),
  );
  return ValueList(
    energyAdvice(
      onBattery: ref.watch(
        batteryStatusProvider.select((b) => b != null && !b.pluggedIn),
      ),
      tdpWatts: tdp?.current,
      minTdpWatts: tdp?.min,
      fpsLimit: fps,
      refreshRate: display.refreshRate,
      screenRates: display.screenRates,
      brightnessPercent: brightness == null ? null : (brightness * 100).round(),
      // The assistant already found the lowest limit.
      measured: tuned ? null : measured,
    ),
  );
});
