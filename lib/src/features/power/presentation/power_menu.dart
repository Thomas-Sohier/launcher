// Layer 5 — the dock's Power menu.
//
// Same dialog language as the Guide overlay: graphite panel over a dark scrim,
// a ruled list whose focused row wears the shared pulsing focus frame, and the
// button hints underneath. Only the entries differ: sleep, restart, power off.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';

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
    final open = ref.watch(powerMenuProvider.select((s) => s != null));
    if (!open) return const SizedBox.shrink();
    return ModalScope(builder: _panel);
  }

  Widget _panel(BuildContext context) {
    final strings = context.launcher.strings;
    final modal = context.style.modal;

    return ModalPanel(
      header: ModalHeader(
        icon: Icons.power_settings_new_rounded,
        title: strings.text('Power options'),
      ),
      body: [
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
      ],
      hints: [
        ControllerHint(button: 'B', label: strings.text('Back')),
        ControllerHint(button: 'A', label: strings.text('OK')),
      ],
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
    return ModalMenuItem(
      icon: icon,
      label: label,
      highlighted: highlighted,
      destructive: action == PowerAction.powerOff,
    );
  }
}
