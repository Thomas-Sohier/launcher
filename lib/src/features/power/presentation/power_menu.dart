// Layer 5 — the dock's Power menu.
//
// Same dialog language as the Guide overlay: graphite panel over a dark scrim,
// a ruled list whose focused row wears the shared pulsing focus frame, and the
// button hints underneath. Only the entries differ: sleep, restart, power off.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class PowerMenu extends ConsumerWidget {
  const PowerMenu({super.key});

  /// Destructive entry: the only row whose glyph is coloured.
  static const dangerColour = Color(0xFFFF6B6B);

  static const _icons = <PowerAction, IconData>{
    PowerAction.sleep: Icons.bedtime_rounded,
    PowerAction.restart: Icons.restart_alt_rounded,
    PowerAction.powerOff: Icons.power_settings_new_rounded,
  };

  static const _labels = <PowerAction, String>{
    PowerAction.sleep: 'Sleep',
    PowerAction.restart: 'Restart',
    PowerAction.powerOff: 'Power off',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(powerMenuProvider) == null) return const SizedBox.shrink();
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final tokens = theme.overlay;
    final scale =
        tokens.scaleFor(MediaQuery.sizeOf(context).height) * scope.uiScale;

    return ColoredBox(
      color: theme.overlayScrim,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: tokens.panelWidth * scale,
              decoration: BoxDecoration(
                color: tokens.panel,
                borderRadius: BorderRadius.circular(tokens.panelRadius * scale),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .45),
                    blurRadius: 40 * scale,
                    offset: Offset(0, 12 * scale),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.headerHorizontalPadding * scale,
                      vertical: tokens.headerVerticalPadding * scale,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.power_settings_new_rounded,
                          color: theme.accent,
                          size: tokens.itemIconSize * scale * 1.6,
                        ),
                        SizedBox(
                          width: tokens.itemHorizontalPadding * scale * .6,
                        ),
                        Expanded(
                          child: Text(
                            strings.text('Power options'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.scaledTextStyle(
                              theme.material.textTheme.headlineSmall,
                              scale,
                              theme.onSurface,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ColoredBox(
                    color: theme.divider,
                    child: SizedBox(
                      height: scale.clamp(1.0, 2.0),
                      width: double.infinity,
                    ),
                  ),
                  SizedBox(height: tokens.itemInset * scale),
                  for (final action in PowerAction.values)
                    Touchable(
                      target: TouchItem(TouchArea.choice, action),
                      child: _PowerItem(
                        action: action,
                        icon: _icons[action] ?? Icons.circle_outlined,
                        label: strings.text(_labels[action] ?? ''),
                        scale: scale,
                      ),
                    ),
                  SizedBox(height: tokens.itemInset * scale),
                  ModalHintFooter(
                    unit: scale,
                    hints: [
                      ControllerHint(
                        button: 'B',
                        label: strings.text('Back'),
                        unit: scale,
                      ),
                      ControllerHint(
                        button: 'A',
                        label: strings.text('OK'),
                        unit: scale,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PowerItem extends ConsumerWidget {
  const _PowerItem({
    required this.action,
    required this.icon,
    required this.label,
    required this.scale,
  });

  final PowerAction action;
  final IconData icon;
  final String label;
  final double scale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      powerMenuProvider.select((current) => current == action),
    );
    final theme = context.launcher.theme;
    final tokens = theme.overlay;
    final destructive = action == PowerAction.powerOff;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.itemInset * scale,
        vertical: tokens.itemInset * scale * .3,
      ),
      child: FocusFrame(
        active: highlighted,
        unit: scale,
        radius: 4 * scale,
        child: AnimatedContainer(
          duration: tokens.animation,
          curve: Curves.easeOutCubic,
          height: tokens.itemHeight * scale,
          padding: EdgeInsets.symmetric(
            horizontal: tokens.itemHorizontalPadding * scale,
          ),
          decoration: BoxDecoration(
            color: highlighted ? tokens.focusedFill : Colors.transparent,
            borderRadius: BorderRadius.circular(4 * scale),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                color: destructive ? PowerMenu.dangerColour : theme.onSurface,
                size: tokens.itemIconSize * scale,
              ),
              SizedBox(width: tokens.itemHorizontalPadding * scale * .7),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    scale,
                    theme.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
