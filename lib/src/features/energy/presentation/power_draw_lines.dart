// What a game draws, in the Informations panel: on average, then under each
// power limit it was played with. Nothing before a few minutes on battery.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class PowerDrawLines extends ConsumerWidget {
  const PowerDrawLines(this.applicationId, {super.key});

  /// The panel does not scroll.
  static const _maxLimits = 3;

  final String applicationId;

  /// `TDP 10 W · 40 FPS`, or the mode of the console.
  static String _limits(AppStrings strings, EnergyKey key) => [
    switch (key) {
      EnergyKey(:final tdpWatts?) => 'TDP $tdpWatts W',
      EnergyKey(:final mode?) => quickModeLabel(strings, mode),
      _ => strings.text('Auto'),
    },
    if (key.fpsLimit case final fps?) '$fps FPS',
  ].join(' · ');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final energy = ref.watch(
      energyLogProvider.select((games) => games.value?[applicationId]),
    );
    final watts = energy?.watts;
    if (energy == null || watts == null) return const SizedBox.shrink();
    final capacity = ref.watch(
      batteryStatusProvider.select((battery) => battery?.fullWattHours),
    );
    final strings = context.launcher.strings;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ModalDetailLine(
          strings.text('Power draw'),
          strings.powerDraw(watts, fullCharge: fullChargeAt(watts, capacity)),
        ),
        for (final (key, average) in energy.mostPlayed(_maxLimits))
          ModalDetailLine(
            _limits(strings, key),
            strings.powerDraw(
              average.watts,
              fullCharge: fullChargeAt(average.watts, capacity),
              gpuPercent: average.gpuPercent?.round(),
              brightnessPercent: average.brightnessPercent?.round(),
            ),
          ),
      ],
    );
  }
}
