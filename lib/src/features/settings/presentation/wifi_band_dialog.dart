// The band a saved Wi-Fi network is kept on (X in Settings › Connections ›
// Wi-Fi networks).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

final wifiBandProvider = modalSliceProvider<WifiBandState>();

class WifiBandDialog extends ConsumerWidget {
  const WifiBandDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Never the selection: the rows select it themselves.
    final network = ref.watch(wifiBandProvider.select((s) => s?.network));
    if (network == null) return const SizedBox.shrink();
    return ModalScope(builder: (context) => _panel(context, network));
  }

  Widget _panel(BuildContext context, WifiNetwork network) {
    final strings = context.launcher.strings;
    return ModalConfirmDialog<WifiBand>(
      panelKey: const ValueKey('wifi-band-dialog'),
      icon: LucideIcons.wifi,
      title: strings.wifiBandOf(network.ssid),
      message: strings.text(
        'Keep to one band if the connection drops when the machine changes '
        'band. The Wi-Fi is cut for a few seconds.',
      ),
      choices: network.bandChoices,
      iconOf: (band) =>
          band == network.band ? LucideIcons.circleDot : LucideIcons.circle,
      labelOf: (band) => strings.text(band.label),
      cancelLabel: strings.text('Cancel'),
      confirmLabel: strings.text('OK'),
      choiceBuilder: (context, band, item) => Consumer(
        builder: (context, ref, _) => item(
          highlighted: ref.watch(
            wifiBandProvider.select((s) => s?.selected == band),
          ),
        ),
      ),
    );
  }
}
