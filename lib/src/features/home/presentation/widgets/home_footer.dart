// Layer 5 — home footer: thin divider, controller/section info on the left and
// the contextual button hints on the right, as on the console HOME menu.

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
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
  });

  final ResponsiveMetrics metrics;
  final String confirmLabel;
  final String? sectionName;
  final bool canSwitchSection;
  final bool canGoBack;

  /// Shows the X Options / Y Favorite shortcuts when an application tile is
  /// selected.
  final bool showTileActions;

  /// The emptiest controller battery, next to the gamepad glyph: the player
  /// sees it without opening Settings. Null when no controller reports one.
  final ControllerBattery? battery;

  /// Current filter of the "All software" grid, changed with L/R; null
  /// elsewhere.
  final String? filterLabel;

  /// Shows the − Search / + Sort hints inside the "All software" grid.
  final bool showLibraryHints;

  /// Shows the − Search hint on the home screen to jump straight into search.
  final bool showQuickSearch;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final style = context.style;
    final strings = scope.strings;
    final m = metrics;
    final statusSize = style.home.statusSize;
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
              color: style.colors.divider,
              child: SizedBox(height: style.home.footerRule),
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: m.safeInset),
              child: LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Icon(
                            Icons.sports_esports_rounded,
                            color: style.colors.onSurface,
                            size: statusSize * 1.15,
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
                                size: statusSize,
                              ),
                            ),
                          ],
                          if (section != null) ...[
                            SizedBox(width: gap),
                            if (canSwitchSection)
                              const Touchable(
                                target: TouchKey(NavKey.l),
                                child: ControllerButtonGlyph(label: 'L'),
                              ),
                            SizedBox(width: gap * .4),
                            Flexible(
                              child: Text(
                                section,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style.text.bodyMuted,
                              ),
                            ),
                            SizedBox(width: gap * .4),
                            if (canSwitchSection)
                              const Touchable(
                                target: TouchKey(NavKey.r),
                                child: ControllerButtonGlyph(label: 'R'),
                              ),
                          ],
                        ],
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * .72,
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
                              SizedBox(width: gap * 1.2),
                              ControllerHint(
                                button: '+',
                                label: strings.text('Sort'),
                              ),
                              SizedBox(width: gap * 1.2),
                            ] else if (showQuickSearch) ...[
                              ControllerHint(
                                button: '−',
                                label: strings.text('Search'),
                              ),
                              SizedBox(width: gap * 1.2),
                            ],
                            if (filter != null) ...[
                              ControllerHint(button: 'R', label: filter),
                              SizedBox(width: gap * 1.2),
                            ],
                            if (showTileActions) ...[
                              ControllerHint(
                                button: 'Y',
                                label: strings.text('Favorite'),
                              ),
                              SizedBox(width: gap * 1.2),
                              ControllerHint(
                                button: 'X',
                                label: strings.text('Options'),
                              ),
                              SizedBox(width: gap * 1.2),
                            ],
                            if (canGoBack) ...[
                              ControllerHint(
                                button: 'B',
                                label: strings.text('Back'),
                              ),
                              SizedBox(width: gap * 1.2),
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
          ),
        ],
      ),
    );
  }
}
