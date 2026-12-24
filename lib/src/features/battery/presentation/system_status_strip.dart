// Clock and batteries at the top of the in-game side panels.
//
// Mount it under `LauncherScope` and `LauncherStyleScope.modal`. It takes the
// width it is given; whatever is absent (no controller, no battery, unknown
// remaining time) is simply not drawn.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/presentation/battery_indicators.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';
import 'package:switch_launcher/src/shared/widgets/minute_ticker.dart';

class SystemStatusStrip extends ConsumerWidget {
  const SystemStatusStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final format = ref.watch(
      settingsProvider.select((s) => s.statusBar.clockFormat),
    );
    final battery = ref.watch(batteryStatusProvider);
    final controllers = ref.watch(visibleControllerBatteriesProvider);
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final text = modal.stripText(style.home.status);
    return Padding(
      padding: modal.stripPadding,
      child: Row(
        children: [
          MinuteTicker(
            now: ref.watch(clockProvider),
            builder: (time) {
              final clock = formatClock(time, format);
              return Semantics(
                label: strings.labelled('Time', clock),
                excludeSemantics: true,
                child: Text(clock, style: text),
              );
            },
          ),
          SizedBox(width: modal.stripGap),
          Expanded(
            // A last resort: four controllers and a long remaining time fit
            // at scale 1, a large system font would shrink rather than clip.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (controllers.isNotEmpty)
                    ControllerBatteriesRow(
                      batteries: controllers,
                      size: modal.stripGlyphSize,
                    ),
                  if (controllers.isNotEmpty && battery != null)
                    SizedBox(width: modal.stripGap),
                  if (battery != null) _machine(context, battery),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _machine(BuildContext context, BatteryStatus battery) {
    final style = context.style;
    final strings = context.launcher.strings;
    final percent = '${battery.percent} %';
    // Meaningless once full.
    final remaining = battery.charge == BatteryCharge.full
        ? null
        : battery.remaining;
    final time = remaining == null || remaining.inMinutes < 1
        ? null
        : strings.batteryTime(remaining);
    return OwnBatteryIndicator(
      status: battery,
      size: style.modal.stripGlyphSize,
      textStyle: style.modal.stripText(style.home.status),
      label: time == null ? percent : '$percent · $time',
      semanticsLabel: [
        '${strings.text('Battery')} $percent',
        if (battery.charging) strings.text('Charging'),
        if (time != null)
          strings.batteryTimeSpoken(time, charging: battery.charging),
      ].join(', '),
    );
  }
}
