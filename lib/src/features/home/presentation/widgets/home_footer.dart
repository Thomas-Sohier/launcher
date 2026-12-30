// Layer 5 — home footer: thin divider, controller/section info on the left and
// the contextual button hints on the right, as on the console HOME menu.

import 'dart:ui' show ImageFilter;

import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controller_battery_glyph.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class HomeFooter extends StatelessWidget {
  const HomeFooter({
    super.key,
    required this.metrics,
    required this.confirmLabel,
    this.sectionName,
    this.canSwitchSection = false,
    this.canGoBack = false,
    this.showTileActions = false,
    this.filterLabel,
    this.showLibraryHints = false,
    this.showQuickSearch = false,
    this.battery,
    this.frosted = false,
  });

  final ResponsiveMetrics metrics;
  final String confirmLabel;
  final String? sectionName;
  final bool canSwitchSection;
  final bool canGoBack;

  /// Shows the X Options / Y Favorite shortcuts when an application tile is
  /// selected.
  final bool showTileActions;

  /// The controller battery about to run out, next to the gamepad glyph: a
  /// reminder within sight of the hints. Null while they are all fine; the
  /// status capsule gives every charge.
  final ControllerBattery? battery;

  /// Current filter of the "All software" grid, changed with L/R; null
  /// elsewhere.
  final String? filterLabel;

  /// Shows the − Search / + Sort hints inside the "All software" grid.
  final bool showLibraryHints;

  /// Shows the − Search hint on the home screen to jump straight into search.
  final bool showQuickSearch;

  /// True when an app hero backdrop is active: renders a frosted glass bar.
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final style = context.style;
    final strings = scope.strings;
    final m = metrics;
    final home = style.home;
    final hintGap = SizedBox(width: home.footerHintGap);
    final gap = SizedBox(width: home.footerGap);
    final section = sectionName;
    final filter = filterLabel;
    final bar = DecoratedBox(
      decoration: frosted ? home.footerGlassBar : style.surfaces.footerBar,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: m.footerInset),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.gamepad2,
                      color: style.colors.tileStatus,
                      size: home.footerIconSize,
                    ),
                    if (battery case final reading?) ...[
                      SizedBox(width: home.footerBatteryGap),
                      Semantics(
                        label: strings.labelled(
                          'Controller battery',
                          reading.percent == null
                              ? reading.name
                              : '${reading.percent} %',
                        ),
                        child: ControllerBatteryGlyph(
                          battery: reading,
                          size: home.footerIconSize,
                        ),
                      ),
                    ],
                    if (section != null) ...[
                      gap,
                      if (canSwitchSection) ...[
                        const Touchable(
                          target: TouchKey(NavKey.l),
                          child: ConsoleGlyph(label: 'L'),
                        ),
                        gap,
                      ],
                      Flexible(
                        child: Text(
                          section,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: home.footerSection,
                        ),
                      ),
                      if (canSwitchSection) ...[
                        gap,
                        const Touchable(
                          target: TouchKey(NavKey.r),
                          child: ConsoleGlyph(label: 'R'),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * home.footerHintsMaxFraction,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showLibraryHints) ...[
                        ControllerHint(
                          button: '−',
                          label: strings.text('Search'),
                        ),
                        hintGap,
                        ControllerHint(
                          button: '+',
                          label: strings.text('Sort'),
                        ),
                        hintGap,
                      ] else if (showQuickSearch) ...[
                        ControllerHint(
                          button: '−',
                          label: strings.text('Search'),
                        ),
                        hintGap,
                      ],
                      if (filter != null) ...[
                        ControllerHint(button: 'R', label: filter),
                        hintGap,
                      ],
                      if (showTileActions) ...[
                        ControllerHint(
                          button: 'Y',
                          label: strings.text('Favorite'),
                        ),
                        hintGap,
                        ControllerHint(
                          button: 'X',
                          label: strings.text('Options'),
                        ),
                        hintGap,
                      ],
                      if (canGoBack) ...[
                        ControllerHint(
                          button: 'B',
                          label: strings.text('Back'),
                        ),
                        hintGap,
                      ],
                      ControllerHint(button: 'A', label: confirmLabel),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return SizedBox(
      height: m.footerHeight,
      child: frosted
          ? ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: home.heroGlassBlur,
                  sigmaY: home.heroGlassBlur,
                ),
                child: bar,
              ),
            )
          : bar,
    );
  }
}
