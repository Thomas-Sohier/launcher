// Layer 5 — the "close the running software?" prompt.
//
// Same dialog language as the Power and Options menus: graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints underneath. The message names both the session
// that will be closed and the application that will start.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/session_switch/application/session_switch_provider.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';

class SessionSwitchDialog extends ConsumerWidget {
  const SessionSwitchDialog({super.key});

  static const _icons = <SessionSwitchChoice, IconData>{
    SessionSwitchChoice.cancel: Icons.undo_rounded,
    SessionSwitchChoice.close: Icons.stop_circle_outlined,
  };

  static const _labels = <SessionSwitchChoice, String>{
    SessionSwitchChoice.cancel: 'Cancel',
    SessionSwitchChoice.close: 'Close and start',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionSwitchProvider);
    if (state == null) return const SizedBox.shrink();
    return LauncherStyleScope.modal(
      child: Builder(builder: (context) => _panel(context, state)),
    );
  }

  Widget _panel(BuildContext context, SessionSwitchState state) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;

    return ModalPanel(
      panelKey: const ValueKey('session-switch-dialog'),
      header: ModalHeader(
        icon: Icons.warning_amber_rounded,
        title: strings.text('Close software?'),
      ),
      body: [
        Padding(
          padding: modal.messagePadding,
          child: Text(
            strings.closeToStart(state.running.title, state.target.title),
            style: style.text.bodyMuted,
          ),
        ),
        for (final choice in SessionSwitchChoice.values)
          Touchable(
            target: TouchItem(TouchArea.choice, choice),
            child: _SessionSwitchItem(
              choice: choice,
              icon: _icons[choice] ?? Icons.circle_outlined,
              label: strings.text(_labels[choice] ?? ''),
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

class _SessionSwitchItem extends ConsumerWidget {
  const _SessionSwitchItem({
    required this.choice,
    required this.icon,
    required this.label,
  });

  final SessionSwitchChoice choice;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      sessionSwitchProvider.select((state) => state?.selected == choice),
    );
    return ModalMenuItem(
      icon: icon,
      label: label,
      highlighted: highlighted,
      destructive: choice == SessionSwitchChoice.close,
    );
  }
}
