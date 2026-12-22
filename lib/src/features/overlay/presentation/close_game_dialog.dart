// The "close the game?" confirmation, drawn above the Guide menu.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

final closeGameProvider = modalSliceProvider<CloseGameState>();

class CloseGameDialog extends ConsumerWidget {
  const CloseGameDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(closeGameProvider.select((s) => s != null));
    return ModalPresence(child: open ? ModalScope(builder: _panel) : null);
  }

  Widget _panel(BuildContext context) {
    final strings = context.launcher.strings;
    return ModalConfirmDialog<CloseGameChoice>(
      panelKey: const ValueKey('close-game-dialog'),
      title: strings.text('Close game?'),
      message: strings.text('Unsaved progress will be lost.'),
      choices: CloseGameChoice.values,
      iconOf: (choice) => switch (choice) {
        CloseGameChoice.cancel => Icons.undo_rounded,
        CloseGameChoice.close => Icons.stop_circle_outlined,
      },
      labelOf: (choice) => strings.text(switch (choice) {
        CloseGameChoice.cancel => 'Cancel',
        CloseGameChoice.close => 'Close game',
      }),
      destructive: CloseGameChoice.close,
      cancelLabel: strings.text('Cancel'),
      confirmLabel: strings.text('OK'),
      choiceBuilder: (context, choice, item) => Consumer(
        builder: (context, ref, _) => item(
          highlighted: ref.watch(
            closeGameProvider.select((state) => state?.selected == choice),
          ),
        ),
      ),
    );
  }
}
