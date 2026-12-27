// Glyphs of the links and radios, shared by the home top bar and the strip of
// the side panels: tunnel, network, Bluetooth.
//
// The top bar draws them `quiet`: one colour, and nothing for what is off.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class NetworkStatusIcon extends StatelessWidget {
  const NetworkStatusIcon({
    super.key,
    required this.status,
    required this.size,
    this.airplane = false,
    this.quiet = false,
  });

  final NetworkStatus status;
  final double size;
  final bool quiet;

  /// Every radio is off: a plane stands for the wireless link. A wired one
  /// still works, and keeps its glyph.
  final bool airplane;

  @override
  Widget build(BuildContext context) {
    final colors = context.style.colors;
    final strings = context.launcher.strings;
    if (airplane && status is! NetworkWired) {
      return Semantics(
        label: strings.text('Airplane mode'),
        child: Icon(
          LucideIcons.plane,
          size: size,
          color: quiet ? colors.onSurface : colors.warning,
        ),
      );
    }
    final (icon, label) = switch (status) {
      NetworkUnknown() => (null, ''),
      NetworkWired() => (LucideIcons.ethernetPort, 'Wired network'),
      NetworkWireless(:final bars) => (
        switch (bars) {
          1 => LucideIcons.wifiLow,
          2 => LucideIcons.wifiHigh,
          _ => LucideIcons.wifi,
        },
        'Wi-Fi',
      ),
      NetworkOffline(medium: NetworkMedium.wired) => (
        LucideIcons.ethernetPort,
        'Offline',
      ),
      NetworkOffline() => (LucideIcons.wifiOff, 'Offline'),
    };
    final offline = status is NetworkOffline;
    if (icon == null || (quiet && offline)) return const SizedBox.shrink();
    final glyph = Icon(
      icon,
      size: size,
      color: offline ? colors.radioOff : colors.onSurface,
    );
    return Semantics(
      label: strings.text(label),
      child: offline && icon == LucideIcons.ethernetPort
          // No struck cable in Lucide: a small cross marks the dead link.
          ? Stack(
              clipBehavior: Clip.none,
              children: [
                glyph,
                Positioned(
                  right: -context.style.home.deadLinkMarkRight(size),
                  bottom: -context.style.home.deadLinkMarkBottom(size),
                  child: Icon(
                    LucideIcons.x,
                    size: context.style.home.deadLinkMarkSize(size),
                    color: colors.danger,
                  ),
                ),
              ],
            )
          : glyph,
    );
  }
}

/// The Bluetooth radio: lit when on, dimmed when off.
class BluetoothStatusIcon extends StatelessWidget {
  const BluetoothStatusIcon({super.key, required this.on, required this.size});

  final bool on;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.style.colors;
    final strings = context.launcher.strings;
    return Semantics(
      label: strings.labelled('Bluetooth', strings.text(on ? 'On' : 'Off')),
      child: Icon(
        LucideIcons.bluetooth,
        size: size,
        color: on ? colors.onSurface : colors.radioOff,
      ),
    );
  }
}

/// The active WireGuard tunnel: a shield, and its [name] when [showName].
class TunnelIndicator extends StatelessWidget {
  const TunnelIndicator({
    super.key,
    required this.name,
    required this.size,
    this.showName = true,
    this.quiet = false,
  });

  final String name;
  final double size;
  final bool showName;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final home = context.style.home;
    final colors = context.style.colors;
    final accent = quiet ? colors.onSurface : colors.accent;
    return Semantics(
      label: 'WireGuard · $name',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.shieldCheck, size: size, color: accent),
          if (showName) ...[
            SizedBox(width: home.statusInnerGap),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: home.status.copyWith(color: accent),
            ),
          ],
        ],
      ),
    );
  }
}

/// [TunnelIndicator] of the tunnel that is up; nothing without one.
class ActiveTunnel extends ConsumerWidget {
  const ActiveTunnel({
    super.key,
    required this.size,
    this.showName = true,
    this.quiet = false,
    this.padding = EdgeInsets.zero,
  });

  final double size;
  final bool showName;
  final bool quiet;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(wireGuardFollowerProvider);
    final name = ref.watch(
      wireGuardProvider.select(
        (s) => s.tunnels.where((t) => t.isUp).firstOrNull?.name,
      ),
    );
    if (name == null || name.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: TunnelIndicator(
        name: name.trim(),
        size: size,
        showName: showName,
        quiet: quiet,
      ),
    );
  }
}

/// [NetworkStatusIcon] of the current link; nothing when it is unknown.
class ActiveNetwork extends ConsumerWidget {
  const ActiveNetwork({
    super.key,
    required this.size,
    this.quiet = false,
    this.padding = EdgeInsets.zero,
  });

  final double size;
  final bool quiet;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(connectivityFollowerProvider);
    final status = ref.watch(networkStatusProvider);
    final airplane =
        ref.watch(connectivityProvider.select((r) => r.airplane)) ?? false;
    final nothing =
        status is NetworkUnknown || (quiet && status is NetworkOffline);
    if (nothing && !airplane) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: NetworkStatusIcon(
        status: status,
        size: size,
        airplane: airplane,
        quiet: quiet,
      ),
    );
  }
}

/// [BluetoothStatusIcon] of the machine; nothing without an adapter.
class ActiveBluetooth extends ConsumerWidget {
  const ActiveBluetooth({
    super.key,
    required this.size,
    this.quiet = false,
    this.padding = EdgeInsets.zero,
  });

  final double size;
  final bool quiet;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(connectivityFollowerProvider);
    final on = ref.watch(connectivityProvider.select((r) => r.bluetooth));
    if (on == null || (quiet && !on)) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: BluetoothStatusIcon(on: on, size: size),
    );
  }
}
