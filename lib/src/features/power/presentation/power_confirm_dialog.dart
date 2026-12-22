// Layer 5 — the "restart / power off?" prompt.
//
// Same dialog language as the Power menu it comes from: graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints inside the panel. Cancel is the default row, so
// a double press of A cannot take the machine down.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class PowerConfirmDialog extends ConsumerWidget {
  const PowerConfirmDialog({super.key});

  static const _icons = <PowerConfirmChoice, IconData>{
    PowerConfirmChoice.cancel: Icons.undo_rounded,
    PowerConfirmChoice.confirm: Icons.power_settings_new_rounded,
  };

  static const _cancelLabel = 'Cancel';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Never the selection: the rows select it themselves.
    final pending = ref.watch(
      powerConfirmProvider.select((state) => state?.action),
    );
    return ModalPresence(
      child: pending == null
          ? null
          : ModalScope(builder: (context) => _panel(context, pending)),
    );
  }

  Widget _panel(BuildContext context, PowerAction pending) {
    final strings = context.launcher.strings;
    final isPowerOff = pending == PowerAction.powerOff;
    final action = strings.text(isPowerOff ? 'Power off' : 'Restart');

    return ModalConfirmDialog<PowerConfirmChoice>(
      panelKey: const ValueKey('power-confirm-dialog'),
      title: strings.labelled('Confirm', action),
      titleColor: context.style.colors.danger,
      message: strings.text(
        isPowerOff
            ? 'The machine will shut down. The launcher follows.'
            : 'The machine will restart. The launcher follows.',
      ),
      choices: PowerConfirmChoice.values,
      iconOf: (choice) => _icons[choice] ?? Icons.circle_outlined,
      // The confirm row names the action: "Yes, restart" beats a bare "Yes"
      // when the panel is read from the couch.
      labelOf: (choice) => strings.text(
        choice == PowerConfirmChoice.confirm
            ? isPowerOff
                  ? 'Yes, shut down'
                  : 'Yes, restart'
            : _cancelLabel,
      ),
      destructive: PowerConfirmChoice.confirm,
      cancelLabel: strings.text('Cancel'),
      confirmLabel: strings.text('OK'),
      choiceBuilder: (context, choice, item) => Consumer(
        builder: (context, ref, _) => item(
          highlighted: ref.watch(
            powerConfirmProvider.select((state) => state?.selected == choice),
          ),
        ),
      ),
    );
  }
}
