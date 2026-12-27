// Settings › Connections › WireGuard, import from a phone: the code to scan,
// then "Add this tunnel?" for what was received. Cancel is the default row.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_config.dart';
import 'package:switch_launcher/src/features/settings/application/phone_import_provider.dart';
import 'package:switch_launcher/src/features/settings/models/phone_import_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

final phoneImportProvider = modalSliceProvider<PhoneImportState>();
final tunnelConfirmProvider = modalSliceProvider<TunnelConfirmState>();

class PhoneImportDialog extends ConsumerWidget {
  const PhoneImportDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(phoneImportProvider) == null) return const SizedBox.shrink();
    return ModalScope(
      designHeight: ModalStyle.qrDialogHeight,
      builder: (context) {
        final strings = context.launcher.strings;
        final modal = context.style.modal;
        return ModalPanel(
          panelKey: const ValueKey('phone-import-dialog'),
          header: ModalHeader(
            icon: LucideIcons.qrCode,
            title: strings.text('Import from a phone'),
          ),
          body: [
            Padding(
              padding: modal.messagePadding,
              child: Text(
                strings.text(
                  'Scan this code with a phone on the same network, then '
                  'choose the .conf file or paste its content. The link works '
                  'once, for 2 minutes.',
                ),
                style: context.style.text.bodyMuted,
              ),
            ),
            const Center(child: _Code()),
            Padding(
              padding: modal.messagePadding,
              child: Text(
                strings.text(
                  'Your private key crosses this network unencrypted: avoid '
                  'public Wi-Fi.',
                ),
                textAlign: TextAlign.center,
                style: context.style.text.itemDetail,
              ),
            ),
          ],
          hints: [ControllerHint(button: 'B', label: strings.text('Cancel'))],
        );
      },
    );
  }
}

/// The code and, under it, the same link in letters.
class _Code extends ConsumerWidget {
  const _Code();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(phoneImportLinkProvider);
    final style = context.style;
    final strings = context.launcher.strings;
    return Column(
      children: [
        if (link == null)
          SizedBox.square(dimension: style.modal.qrCodeSize)
        else
          QrCodeView(data: link, label: strings.text('QR code to scan')),
        SizedBox(height: style.modal.itemInset),
        Text(
          link ?? strings.text('In progress…'),
          style: style.text.itemDetail,
        ),
      ],
    );
  }
}

class TunnelConfirmDialog extends ConsumerWidget {
  const TunnelConfirmDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Never the selection: the rows select it themselves.
    final config = ref.watch(tunnelConfirmProvider.select((s) => s?.config));
    return ModalPresence(
      child: config == null
          ? null
          : ModalScope(builder: (context) => _panel(context, config)),
    );
  }

  Widget _panel(BuildContext context, WireGuardConfig config) {
    final strings = context.launcher.strings;
    return ModalConfirmDialog<TunnelChoice>(
      panelKey: const ValueKey('tunnel-confirm-dialog'),
      icon: LucideIcons.keyRound,
      title: strings.text('Add this tunnel?'),
      message: strings.receivedTunnelNote(
        name: config.name,
        servers: config.servers,
        addresses: config.addresses,
        routesEverything: config.routesEverything,
      ),
      choices: TunnelChoice.values,
      iconOf: (choice) => switch (choice) {
        TunnelChoice.cancel => LucideIcons.rotateCcw,
        TunnelChoice.add => LucideIcons.plus,
      },
      labelOf: (choice) => strings.text(switch (choice) {
        TunnelChoice.cancel => 'Cancel',
        TunnelChoice.add => 'Yes, add and connect',
      }),
      cancelLabel: strings.text('Cancel'),
      confirmLabel: strings.text('OK'),
      choiceBuilder: (context, choice, item) => Consumer(
        builder: (context, ref, _) => item(
          highlighted: ref.watch(
            tunnelConfirmProvider.select((s) => s?.selected == choice),
          ),
        ),
      ),
    );
  }
}
