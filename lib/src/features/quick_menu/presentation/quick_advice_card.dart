// What would make the battery last longer in the game on screen, under the
// power rows. Not there when nothing is worth saying.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/energy/models/energy_advice.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_energy.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

String energyAdviceText(EnergyAdvice advice, AppStrings strings) =>
    switch (advice) {
      LimitFrames() => strings.text(
        'No frame limit: 30 or 60 FPS would let the console rest.',
      ),
      SlowerScreen(:final hz, :final lowest) => strings.adviceSlowerScreen(
        hz,
        lowest,
      ),
      LowerTdp(:final gpuPercent, :final watts) => strings.adviceLowerTdp(
        gpuPercent,
        watts,
      ),
      DimScreen(:final percent) => strings.adviceDimScreen(percent),
    };

class QuickAdviceCard extends ConsumerWidget {
  const QuickAdviceCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final advice = ref.watch(quickAdviceProvider);
    if (advice.isEmpty) return const SizedBox.shrink();
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    return Padding(
      padding: EdgeInsets.only(top: surfaces.consoleRowGap),
      child: Container(
        padding: style.modal.perfCardPadding,
        decoration: surfaces.quickRecessedCard,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              strings.text('To last longer'),
              style: style.text.quickCardTitle,
            ),
            for (final line in advice) ...[
              SizedBox(height: surfaces.consoleSmallGap),
              Text(
                energyAdviceText(line, strings),
                style: style.text.consoleRowDescription,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
