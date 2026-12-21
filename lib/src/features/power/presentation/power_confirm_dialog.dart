// Layer 5 — the "restart / power off?" prompt.
//
// Same dialog language as the Power menu it comes from: graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints inside the panel. Cancel is the default row, so
// a double press of A cannot take the machine down.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/rule.dart';

class PowerConfirmDialog extends ConsumerWidget {
  const PowerConfirmDialog({super.key});

  static const _icons = <PowerConfirmChoice, IconData>{
    PowerConfirmChoice.cancel: Icons.undo_rounded,
    PowerConfirmChoice.confirm: Icons.power_settings_new_rounded,
  };

  static const _cancelLabel = 'Cancel';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(powerConfirmProvider);
    if (state == null) return const SizedBox.shrink();
    return LauncherStyleScope.modal(
      child: Builder(builder: (context) => _panel(context, state)),
    );
  }

  Widget _panel(BuildContext context, PowerConfirmState state) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;
    final action = strings.text(state.isPowerOff ? 'Power off' : 'Restart');

    return ColoredBox(
      color: style.colors.scrim,
      child: Center(
        child: Container(
          key: const ValueKey('power-confirm-dialog'),
          width: modal.panelWidth,
          decoration: style.surfaces.panel,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: modal.headerPadding,
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: style.colors.danger,
                      size: modal.headerIconSize,
                    ),
                    SizedBox(width: modal.headerIconGap),
                    Expanded(
                      child: Text(
                        strings.labelled('Confirm', action),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.dialogTitle,
                      ),
                    ),
                  ],
                ),
              ),
              const Rule(),
              Padding(
                padding: modal.messagePadding,
                child: Text(
                  strings.text(
                    state.isPowerOff
                        ? 'The machine will shut down. The launcher follows.'
                        : 'The machine will restart. The launcher follows.',
                  ),
                  style: style.text.bodyMuted,
                ),
              ),
              for (final choice in PowerConfirmChoice.values)
                Touchable(
                  target: TouchItem(TouchArea.choice, choice),
                  child: _PowerConfirmItem(
                    choice: choice,
                    // The confirm row names the action: "Yes, restart" beats a
                    // bare "Yes" when the panel is read from the couch.
                    label: strings.text(
                      choice == PowerConfirmChoice.confirm
                          ? state.isPowerOff
                                ? 'Yes, shut down'
                                : 'Yes, restart'
                          : _cancelLabel,
                    ),
                    icon: _icons[choice] ?? Icons.circle_outlined,
                  ),
                ),
              SizedBox(height: modal.itemInset),
              ModalHintFooter(
                hints: [
                  ControllerHint(button: 'B', label: strings.text('Cancel')),
                  ControllerHint(button: 'A', label: strings.text('OK')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PowerConfirmItem extends ConsumerWidget {
  const _PowerConfirmItem({
    required this.choice,
    required this.label,
    required this.icon,
  });

  final PowerConfirmChoice choice;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      powerConfirmProvider.select((state) => state?.selected == choice),
    );
    final style = context.style;
    final modal = style.modal;
    final destructive = choice == PowerConfirmChoice.confirm;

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
