// Layer 5 — the dock's Power menu.
//
// Same dialog language as the Guide overlay: graphite panel over a dark scrim,
// action rows, and the button hints underneath: sleep, restart, power off.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class PowerMenu extends ConsumerWidget {
  const PowerMenu({super.key});

  static const _icons = <PowerAction, IconData>{
    PowerAction.sleep: LucideIcons.moon,
    PowerAction.restart: LucideIcons.rotateCw,
    PowerAction.powerOff: LucideIcons.power,
  };

  static const _labels = <PowerAction, String>{
    PowerAction.restart: 'Restart',
    PowerAction.powerOff: 'Power off',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(powerMenuProvider.select((s) => s != null));
    return ModalPresence(child: open ? ModalScope(builder: _panel) : null);
  }

  Widget _panel(BuildContext context) {
    final strings = context.launcher.strings;
    final modal = context.style.modal;

    return ModalPanel(
      narrow: true,
      header: ModalHeader(
        icon: LucideIcons.power,
        title: strings.text('Power options'),
      ),
      body: [
        SizedBox(height: modal.dialogInset),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: modal.dialogInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, action) in PowerAction.values.indexed) ...[
                if (index > 0) SizedBox(height: modal.dialogRowGap),
                Touchable(
                  target: TouchItem(TouchArea.choice, action),
                  child: _PowerItem(
                    action: action,
                    icon: _icons[action] ?? LucideIcons.circle,
                    label: action == PowerAction.sleep
                        ? strings.sleepAction
                        : strings.text(_labels[action] ?? ''),
                  ),
                ),
              ],
            ],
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
    return ConsoleActionRow(
      icon: icon,
      label: label,
      focused: highlighted,
      destructive: action == PowerAction.powerOff,
    );
  }
}
