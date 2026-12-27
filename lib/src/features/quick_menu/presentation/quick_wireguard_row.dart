// The WireGuard line of the quick menu: tunnel in use, address of the machine,
// and the list of tunnels behind the chevrons.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_row.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class QuickWireGuardRow extends ConsumerWidget {
  const QuickWireGuardRow({super.key, required this.focused});

  final bool focused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final reason = ref.watch(
      quickRowViewProvider((
        QuickRow.wireGuard,
        strings,
      )).select((view) => view.reason),
    );
    final tunnels = ref.watch(wireGuardProvider).tunnels;
    final address = ref.watch(
      networkStatusProvider.select(
        (status) => switch (status) {
          NetworkWired(:final address) ||
          NetworkWireless(:final address) => address,
          NetworkOffline() || NetworkUnknown() => null,
        },
      ),
    );
    final up = reason == null ? tunnels.where((t) => t.isUp).firstOrNull : null;
    final touch = quickTouchOf(context);
    final link = up == null ? null : strings.connectionLink(up.link);
    return ConsoleWireGuardRow(
      icon: up == null ? LucideIcons.keyRound : LucideIcons.shieldCheck,
      title: strings.text(quickRowLabels[QuickRow.wireGuard]!),
      statusLabel: switch (up) {
        null when reason != null && tunnels.isNotEmpty => strings.text('Cut'),
        null => strings.text('Inactive'),
        final tunnel when tunnel.link == ConnectionLink.connecting =>
          strings.text('Connecting…'),
        _ => strings.text('Active'),
      },
      subtitle:
          reason ??
          switch (up) {
            null => strings.text('No tunnel connected'),
            final tunnel when tunnel.link == ConnectionLink.connecting =>
              tunnel.name,
            final tunnel when address != null && address.isNotEmpty =>
              '${tunnel.name} · $address',
            final tunnel =>
              link == null ? tunnel.name : '${tunnel.name} · $link',
          },
      tunnelLabel:
          up?.name ?? (reason == null ? strings.text('Turned off') : '—'),
      active: up != null,
      disabled: reason != null,
      focused: focused,
      onPrev: touch == null
          ? null
          : () => touch(const QuickStep(QuickRow.wireGuard, -1)),
      onNext: touch == null
          ? null
          : () => touch(const QuickStep(QuickRow.wireGuard, 1)),
    );
  }
}
