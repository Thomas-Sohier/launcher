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
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/rule.dart';

class PowerMenu extends ConsumerWidget {
  const PowerMenu({super.key});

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
    return LauncherStyleScope.modal(child: Builder(builder: _panel));
  }

  Widget _panel(BuildContext context) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;

    return ColoredBox(
      color: style.colors.scrim,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: modal.panelWidth,
              decoration: style.surfaces.panel,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: modal.headerPadding,
                    child: Row(
                      children: [
                        Icon(
                          Icons.power_settings_new_rounded,
                          color: style.colors.accent,
                          size: modal.headerIconSize,
                        ),
                        SizedBox(width: modal.headerIconGap),
                        Expanded(
                          child: Text(
                            strings.text('Power options'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.text.dialogTitle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Rule(),
                  SizedBox(height: modal.itemInset),
                  for (final action in PowerAction.values)
                    Touchable(
                      target: TouchItem(TouchArea.choice, action),
                      child: _PowerItem(
                        action: action,
                        icon: _icons[action] ?? Icons.circle_outlined,
                        label: strings.text(_labels[action] ?? ''),
                      ),
                    ),
                  SizedBox(height: modal.itemInset),
                  ModalHintFooter(
                    hints: [
                      ControllerHint(button: 'B', label: strings.text('Back')),
                      ControllerHint(button: 'A', label: strings.text('OK')),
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
  });

  final PowerAction action;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      powerMenuProvider.select((current) => current == action),
    );
    final style = context.style;
    final modal = style.modal;
    final destructive = action == PowerAction.powerOff;

    return Padding(
      padding: modal.itemMargin,
      child: FocusFrame(
        active: highlighted,
        radius: style.radii.small,
        child: AnimatedContainer(
          duration: modal.animation,
          curve: Curves.easeOutCubic,
          height: modal.itemHeight,
          padding: modal.itemPadding,
          decoration: style.surfaces.menuRow(focused: highlighted),
          child: Row(
            children: [
              Icon(
                icon,
                color: destructive
                    ? style.colors.danger
                    : style.colors.onSurface,
                size: modal.itemIconSize,
              ),
              SizedBox(width: modal.itemIconGap),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.menuItem,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
