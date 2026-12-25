// Layer 5 — the "close the paused session before leaving?" prompt.
//
// Same dialog language as PowerConfirmDialog and SessionSwitchDialog: graphite
// panel over a dark scrim, a ruled list whose focused row wears the shared
// pulsing focus frame, and the button hints inside the panel. Cancel is the
// default row so a double press of A cannot discard unsaved progress.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_exit_confirm_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Read-only view of the modal slot while it holds [SessionExitConfirmState].
final sessionExitConfirmProvider =
    modalSliceProvider<SessionExitConfirmState>();

class SessionExitConfirmDialog extends ConsumerWidget {
  const SessionExitConfirmDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Never the selection: the rows select it themselves.
    final pending = ref.watch(
      sessionExitConfirmProvider.select(
        (state) => state == null
            ? null
            : (runningTitle: state.runningTitle, reason: state.reason),
      ),
    );
    return ModalPresence(
      child: pending == null
          ? null
          : ModalScope(
              builder: (context) =>
                  _panel(context, pending.runningTitle, pending.reason),
            ),
    );
  }

  Widget _panel(
    BuildContext context,
    String runningTitle,
    SessionExitReason reason,
  ) {
    final strings = context.launcher.strings;
    final title = strings.text(switch (reason) {
      SessionExitReason.desktopMode => 'Switch to desktop?',
      SessionExitReason.updateRestart => 'Restart to finish update?',
    });
    final suffix = strings.text(switch (reason) {
      SessionExitReason.desktopMode =>
        'is paused and will be closed before switching to the desktop. '
            'Unsaved progress will be lost.',
      SessionExitReason.updateRestart =>
        'is paused and will be closed before restarting. '
            'Unsaved progress will be lost.',
    });
    final confirmLabel = strings.text(switch (reason) {
      SessionExitReason.desktopMode => 'Close game and switch',
      SessionExitReason.updateRestart => 'Close game and restart',
    });
    final confirmIcon = switch (reason) {
      SessionExitReason.desktopMode => Icons.desktop_windows_rounded,
      SessionExitReason.updateRestart => Icons.restart_alt_rounded,
    };

    return ModalConfirmDialog<SessionExitChoice>(
      panelKey: const ValueKey('session-exit-confirm-dialog'),
      title: title,
      titleColor: context.style.colors.danger,
      message: '${strings.quoted(runningTitle)} $suffix',
      choices: SessionExitChoice.values,
      iconOf: (choice) => switch (choice) {
        SessionExitChoice.cancel => Icons.undo_rounded,
        SessionExitChoice.closeAndContinue => confirmIcon,
      },
      labelOf: (choice) => switch (choice) {
        SessionExitChoice.cancel => strings.text('Cancel'),
        SessionExitChoice.closeAndContinue => confirmLabel,
      },
      destructive: SessionExitChoice.closeAndContinue,
      cancelLabel: strings.text('Cancel'),
      confirmLabel: strings.text('OK'),
      choiceBuilder: (context, choice, item) => Consumer(
        builder: (context, ref, _) => item(
          highlighted: ref.watch(
            sessionExitConfirmProvider.select(
              (state) => state?.selected == choice,
            ),
          ),
        ),
      ),
    );
  }
}
