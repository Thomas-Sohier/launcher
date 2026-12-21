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
    return ModalScope(builder: (context) => _panel(context, state));
  }

  Widget _panel(BuildContext context, PowerConfirmState state) {
    final strings = context.launcher.strings;
    final action = strings.text(state.isPowerOff ? 'Power off' : 'Restart');

    return ModalConfirmDialog<PowerConfirmChoice>(
      panelKey: const ValueKey('power-confirm-dialog'),
      title: strings.labelled('Confirm', action),
      titleColor: context.style.colors.danger,
      message: strings.text(
        state.isPowerOff
            ? 'The machine will shut down. The launcher follows.'
            : 'The machine will restart. The launcher follows.',
      ),
      choices: PowerConfirmChoice.values,
      iconOf: (choice) => _icons[choice] ?? Icons.circle_outlined,
      // The confirm row names the action: "Yes, restart" beats a bare "Yes"
      // when the panel is read from the couch.
      labelOf: (choice) => strings.text(
        choice == PowerConfirmChoice.confirm
            ? state.isPowerOff
                  ? 'Yes, shut down'
                  : 'Yes, restart'
            : _cancelLabel,
      ),
      destructive: PowerConfirmChoice.confirm,
      isSelected: (ref, choice) => ref.watch(
        powerConfirmProvider.select((state) => state?.selected == choice),
      ),
      cancelLabel: strings.text('Cancel'),
      okLabel: strings.text('OK'),
    );
  }
}
