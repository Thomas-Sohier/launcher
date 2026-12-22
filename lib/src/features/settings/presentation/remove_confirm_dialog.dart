// "Remove it?", asked before Settings forgets an added application or a game
// folder. Cancel is the default row.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

final removeConfirmProvider = modalSliceProvider<RemoveConfirmState>();

class RemoveConfirmDialog extends ConsumerWidget {
  const RemoveConfirmDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Never the selection: the rows select it themselves.
    final (target, name) = ref.watch(
      removeConfirmProvider.select((s) => (s?.target, s?.name)),
    );
    if (target == null || name == null) return const SizedBox.shrink();
    return ModalScope(builder: (context) => _panel(context, target, name));
  }

  Widget _panel(BuildContext context, RemoveTarget target, String name) {
    final strings = context.launcher.strings;
    final application = target == RemoveTarget.application;
    return ModalConfirmDialog<RemoveChoice>(
      panelKey: const ValueKey('remove-confirm-dialog'),
      title: strings.text(
        application ? 'Remove this application?' : 'Remove this folder?',
      ),
      titleColor: context.style.colors.danger,
      message: application
          ? strings.removedApplicationNote(name)
          : strings.removedFolderNote(name),
      choices: RemoveChoice.values,
      iconOf: (choice) => choice == RemoveChoice.cancel
          ? Icons.undo_rounded
          : Icons.delete_outline,
      labelOf: (choice) => strings.text(
        choice == RemoveChoice.cancel ? 'Cancel' : 'Yes, remove',
      ),
      destructive: RemoveChoice.remove,
      cancelLabel: strings.text('Cancel'),
      confirmLabel: strings.text('OK'),
      choiceBuilder: (context, choice, item) => Consumer(
        builder: (context, ref, _) => item(
          highlighted: ref.watch(
            removeConfirmProvider.select((s) => s?.selected == choice),
          ),
        ),
      ),
    );
  }
}
