// What a game draws, in the Informations panel: on average, then under each
// power limit it was played with. Nothing before a few minutes on battery.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class PowerDrawLines extends ConsumerWidget {
  const PowerDrawLines(this.applicationId, {super.key});

  /// The panel does not scroll.
  static const _maxLimits = 3;

  final String applicationId;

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
        for (final (tdp, average) in energy.mostPlayed(_maxLimits))
          ModalDetailLine(
            'TDP $tdp W',
            strings.powerDraw(
              average.watts,
              fullCharge: fullChargeAt(average.watts, capacity),
              gpuPercent: average.gpuPercent?.round(),
            ),
          ),
      ],
    );
  }
}
