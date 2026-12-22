// Layer 5 — the "close the running software?" prompt.
//
// Same dialog language as the Power and Options menus: graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints underneath. The message names both the session
// that will be closed and the application that will start.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/session_switch/application/session_switch_provider.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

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
    final titles = ref.watch(
      sessionSwitchProvider.select(
        (state) => state == null
            ? null
            : (running: state.running.title, target: state.target.title),
      ),
    );
    return ModalPresence(
      child: titles == null
          ? null
          : ModalScope(
              builder: (context) =>
                  _panel(context, titles.running, titles.target),
            ),
    );
  }

  Widget _panel(BuildContext context, String running, String target) {
    final strings = context.launcher.strings;

    return ModalConfirmDialog<SessionSwitchChoice>(
      panelKey: const ValueKey('session-switch-dialog'),
      title: strings.text('Close software?'),
      message: strings.closeToStart(running, target),
      choices: SessionSwitchChoice.values,
      iconOf: (choice) => _icons[choice] ?? Icons.circle_outlined,
      labelOf: (choice) => strings.text(_labels[choice] ?? ''),
      destructive: SessionSwitchChoice.close,
      cancelLabel: strings.text('Cancel'),
      confirmLabel: strings.text('OK'),
      choiceBuilder: (context, choice, item) => Consumer(
        builder: (context, ref, _) => item(
          highlighted: ref.watch(
            sessionSwitchProvider.select((state) => state?.selected == choice),
          ),
        ),
      ),
    );
  }
}
