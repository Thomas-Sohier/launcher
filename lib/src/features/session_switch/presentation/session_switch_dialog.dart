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
    return ModalScope(builder: (context) => _panel(context, state));
  }

  Widget _panel(BuildContext context, SessionSwitchState state) {
    final strings = context.launcher.strings;

    return ModalConfirmDialog<SessionSwitchChoice>(
      panelKey: const ValueKey('session-switch-dialog'),
      title: strings.text('Close software?'),
      message: strings.closeToStart(state.running.title, state.target.title),
      choices: SessionSwitchChoice.values,
      iconOf: (choice) => _icons[choice] ?? Icons.circle_outlined,
      labelOf: (choice) => strings.text(_labels[choice] ?? ''),
      destructive: SessionSwitchChoice.close,
      isSelected: (ref, choice) => ref.watch(
        sessionSwitchProvider.select((state) => state?.selected == choice),
      ),
      cancelLabel: strings.text('Cancel'),
      okLabel: strings.text('OK'),
    );
  }
}
