// "Remove it?", asked before Settings forgets an added application, a game
// folder or a saved connection. Cancel is the default row.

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
    return ModalConfirmDialog<RemoveChoice>(
      panelKey: const ValueKey('remove-confirm-dialog'),
      title: strings.text(switch (target) {
        RemoveTarget.application => 'Remove this application?',
        RemoveTarget.gameFolder => 'Remove this folder?',
        RemoveTarget.wifiNetwork => 'Forget this network?',
        RemoveTarget.bluetoothDevice => 'Forget this device?',
        RemoveTarget.wireGuardTunnel => 'Remove this tunnel?',
        RemoveTarget.interfaceSettings => 'Confirm settings reset?',
      }),
      titleColor: context.style.colors.danger,
      message: switch (target) {
        RemoveTarget.application => strings.removedApplicationNote(name),
        RemoveTarget.gameFolder => strings.removedFolderNote(name),
        RemoveTarget.wifiNetwork => strings.forgottenNetworkNote(name),
        RemoveTarget.bluetoothDevice => strings.forgottenDeviceNote(name),
        RemoveTarget.wireGuardTunnel => strings.removedTunnelNote(name),
        RemoveTarget.interfaceSettings => strings.text(
          'Appearance, home, status bar, sounds and quick menu go back to their defaults. Your games, folders, favourites, profile and language are kept.',
        ),
      },
      choices: RemoveChoice.values,
      iconOf: (choice) => choice == RemoveChoice.cancel
          ? LucideIcons.rotateCcw
          : LucideIcons.trash2,
      labelOf: (choice) => strings.text(
        choice == RemoveChoice.cancel
            ? 'Cancel'
            : target == RemoveTarget.interfaceSettings
            ? 'Yes, reset'
            : 'Yes, remove',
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
