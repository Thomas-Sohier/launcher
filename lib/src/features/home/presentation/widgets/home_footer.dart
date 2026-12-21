// Layer 5 — home footer: thin divider, controller/section info on the left and
// the contextual button hints on the right, as on the console HOME menu.

import 'package:flutter/material.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_battery_glyph.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';

class HomeFooter extends StatelessWidget {
  const HomeFooter({
    super.key,
    required this.metrics,
    required this.confirmLabel,
    this.sectionName,
    this.canSwitchSection = false,
    this.canGoBack = false,
    this.filterLabel,
    this.battery,
  });

  final ResponsiveMetrics metrics;
  final String confirmLabel;
  final String? sectionName;
  final bool canSwitchSection;
  final bool canGoBack;

  /// The emptiest controller battery, next to the gamepad glyph: the player
  /// sees it without opening Settings. Null when no controller reports one.
  final ControllerBattery? battery;

  /// Current filter of the "All software" grid, changed with L/R; null
  /// elsewhere.
  final String? filterLabel;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final m = metrics;
    final unit = m.scale;
    final gap = m.safeInset * .5;
    final section = sectionName;
    final filter = filterLabel;
    return SizedBox(
      height: m.footerHeight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: m.safeInset * .55),
            child: ColoredBox(
              color: theme.divider,
              child: SizedBox(height: (unit * 1.5).clamp(1.0, 3.0)),
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: m.safeInset),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.sports_esports_rounded,
                          color: theme.onSurface,
                          size: m.statusFontSize * 1.15,
                        ),
                        if (battery case final reading?) ...[
                          SizedBox(width: gap * .4),
                          Semantics(
                            label: strings.labelled(
                              'Controller battery',
                              reading.percent == null
                                  ? reading.name
                                  : '${reading.percent} %',
                            ),
                            child: ControllerBatteryGlyph(
                              battery: reading,
                              size: m.statusFontSize,
                            ),
                          ),
                        ],
                        if (section != null) ...[
                          SizedBox(width: gap),
                          if (canSwitchSection)
                            Touchable(
                              target: const TouchKey(NavKey.l),
                              child: ControllerButtonGlyph(
                                label: 'L',
                                unit: unit,
                              ),
                            ),
                          SizedBox(width: gap * .4),
                          Flexible(
                            child: Text(
                              section,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.scaledTextStyle(
                                theme.material.textTheme.bodyLarge,
                                unit,
                                theme.muted,
                              ),
                            ),
                          ),
                          SizedBox(width: gap * .4),
                          if (canSwitchSection)
                            Touchable(
                              target: const TouchKey(NavKey.r),
                              child: ControllerButtonGlyph(
                                label: 'R',
                                unit: unit,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  if (filter != null) ...[
                    ControllerHint(button: 'R', label: filter, unit: unit),
                    SizedBox(width: gap * 1.2),
                  ],
                  if (canGoBack) ...[
                    ControllerHint(
                      button: 'B',
                      label: scope.strings.text('Back'),
                      unit: unit,
                    ),
                    SizedBox(width: gap * 1.2),
                  ],
                  ControllerHint(button: 'A', label: confirmLabel, unit: unit),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
