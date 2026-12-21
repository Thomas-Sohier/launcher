// Layer 5 — the "restart / power off?" prompt.
//
// Same dialog language as the Power menu it comes from: graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints inside the panel. Cancel is the default row, so
// a double press of A cannot take the machine down.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';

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

    return ModalPanel(
      panelKey: const ValueKey('power-confirm-dialog'),
      header: ModalHeader(
        icon: Icons.warning_amber_rounded,
        iconColor: style.colors.danger,
        title: strings.labelled('Confirm', action),
      ),
      body: [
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
      ],
      hints: [
        ControllerHint(button: 'B', label: strings.text('Cancel')),
        ControllerHint(button: 'A', label: strings.text('OK')),
      ],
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
    return ModalMenuItem(
      icon: icon,
      label: label,
      highlighted: highlighted,
      destructive: choice == PowerConfirmChoice.confirm,
    );
  }
}
