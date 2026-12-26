// Layer 5 — the dock's Power menu.
//
// Same dialog language as the Guide overlay: graphite panel over a dark scrim,
// a ruled list whose focused row wears the shared pulsing focus frame, and the
// button hints underneath. Only the entries differ: sleep, restart, power off.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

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
    return ModalPresence(child: open ? ModalScope(builder: _panel) : null);
  }

  Widget _panel(BuildContext context) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;
    final surfaces = style.surfaces;

    return ModalPanel(
      header: ModalHeader(
        icon: Icons.power_settings_new_rounded,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.text('Power options'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.dialogTitle,
            ),
            const _HardwareSubtitle(),
          ],
        ),
      ),
      body: [
        SizedBox(height: modal.itemInset),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: modal.itemInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, action) in PowerAction.values.indexed) ...[
                if (index > 0) SizedBox(height: surfaces.consoleRowGap),
                Touchable(
                  target: TouchItem(TouchArea.choice, action),
                  child: _PowerItem(
                    action: action,
                    icon: _icons[action] ?? Icons.circle_outlined,
                    label: strings.text(_labels[action] ?? ''),
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: modal.itemInset),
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

class _HardwareSubtitle extends ConsumerWidget {
  const _HardwareSubtitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(systemInfoProvider).value;
    final parts = [
      if (info?.machine case final machine? when machine.trim().isNotEmpty)
        machine.trim(),
      if (info?.operatingSystem case final os? when os.trim().isNotEmpty)
        os.trim(),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    final style = context.style;
    return Padding(
      padding: EdgeInsets.only(top: style.modal.titleGap),
      child: Text(
        parts.join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style.text.consoleRowDescription,
      ),
    );
  }
}
