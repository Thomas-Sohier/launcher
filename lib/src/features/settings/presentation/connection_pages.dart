// The lists of Settings › Connections: Wi-Fi networks, Bluetooth devices,
// WireGuard tunnels.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class ConnectionsList extends ConsumerWidget {
  const ConnectionsList({
    super.key,
    this.fixedNav,
    this.fixedEntries,
    required this.list,
  });

  /// Navigation and rows frozen for previews.
  final SettingsNavState? fixedNav;
  final List<ConnectionEntry>? fixedEntries;
  final ConnectionList list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    if (fixedEntries == null) ref.watch(connectionCursorProvider(list));
    final List<ConnectionEntry> entries =
        fixedEntries ?? ref.watch(connectionEntriesProvider(list));
    return SettingsListPage(
      fixedNav: fixedNav,
      storageKey: 'settings-connections-${list.name}',
      heading: PageBreadcrumb(
        parent: strings.text('Connections'),
        current: strings.text(list.title),
      ),
      count: entries.length,
      empty: _empty(entries, strings),
      row: (index, {required selected, required showRule}) {
        final entry = entries[index];
        final (:icon, :accent, :title, :subtitle) = _describe(entry, strings);
        if (entry case TunnelEntry(:final tunnel)) {
          final isActive = tunnel.link == ConnectionLink.connected;
          return Padding(
            padding: EdgeInsets.only(
              bottom: context.style.surfaces.consoleRowGap,
            ),
            child: ConsoleWireGuardRow(
              icon: Icons.shield_outlined,
              title: tunnel.name,
              statusLabel:
                  strings.connectionLink(tunnel.link) ??
                  strings.text('Turned off'),
              subtitle: subtitle ?? tunnel.name,
              tunnelLabel: tunnel.name,
              active: isActive,
              focused: selected,
            ),
          );
        }
        final isWifiActive =
            entry is WifiEntry &&
            entry.network.link == ConnectionLink.connected;
        final isBtActive = entry is BluetoothEntry && entry.device.connected;
        final isSecuredWifi =
            entry is WifiEntry && entry.network.security != WifiSecurity.open;
        return ConsoleListCardRow(
          leading: _ConnectionIconBadge(icon: icon, active: accent),
          title: title,
          subtitle: subtitle,
          badgeText: isWifiActive || isBtActive
              ? strings.connectionLink(ConnectionLink.connected)
              : null,
          trailing: isSecuredWifi
              ? Icon(
                  Icons.lock_outline_rounded,
                  size: context.style.surfaces.consoleIconSize * .78,
                  color: context.style.colors.textSubtle,
                )
              : null,
          active: isWifiActive || isBtActive,
          selected: selected,
          navigates: entry is WifiEntry && entry.hasPage,
        );
      },
    );
  }

  /// Shown under the rows while the list holds nothing but its command.
  Widget? _empty(List<ConnectionEntry> entries, AppStrings strings) {
    final icon = switch (list) {
      ConnectionList.wifi => Icons.wifi_off,
      ConnectionList.bluetooth => Icons.bluetooth_disabled_rounded,
      ConnectionList.wireGuard => Icons.vpn_key_off_rounded,
    };
    if (entries.isEmpty) {
      return EmptyState(
        icon: icon,
        title: strings.text('Unavailable'),
        message: strings.text(switch (list) {
          ConnectionList.wifi =>
            'No Wi-Fi adapter, or NetworkManager does not run here.',
          ConnectionList.bluetooth =>
            'No Bluetooth adapter, or BlueZ does not run here.',
          ConnectionList.wireGuard => 'NetworkManager does not run here.',
        }),
      );
    }
    return switch (entries) {
      [CommandEntry(command: ConnectionCommand.scanWifi)] => EmptyState(
        icon: icon,
        title: strings.text('No network found'),
        message: strings.text('Networks in range appear here.'),
      ),
      [
        CommandEntry(
          command: ConnectionCommand.scanBluetooth ||
              ConnectionCommand.stopBluetoothScan,
        ),
      ] =>
        EmptyState(
          icon: icon,
          title: strings.text('No device found'),
          message: strings.text(
            'Put the device in pairing mode, then search for it.',
          ),
        ),
      [
        CommandEntry(command: ConnectionCommand.importTunnel),
        CommandEntry(command: ConnectionCommand.importFromPhone),
      ] =>
        EmptyState(
          icon: icon,
          title: strings.text('No tunnel'),
          message: strings.text(
            'Pick the .conf file given by your VPN, on this machine or on your '
            'phone: its name becomes the name of the tunnel.',
          ),
        ),
      _ => null,
    };
  }
}

({IconData icon, bool accent, String title, String? subtitle}) _describe(
  ConnectionEntry entry,
  AppStrings strings,
) => switch (entry) {
  CommandEntry(:final command) => (
    icon: switch (command) {
      ConnectionCommand.turnOnWifi ||
      ConnectionCommand.turnOnBluetooth => Icons.power_settings_new_rounded,
      ConnectionCommand.scanWifi ||
      ConnectionCommand.scanBluetooth => Icons.search_rounded,
      ConnectionCommand.stopBluetoothScan => Icons.stop_rounded,
      ConnectionCommand.importTunnel => Icons.add,
      ConnectionCommand.importFromPhone => Icons.qr_code_2_rounded,
    },
    accent: true,
    title: strings.text(command.label),
    subtitle: null,
  ),
  WifiEntry(:final network) => (
    icon: switch (network.bars) {
      1 => Icons.wifi_1_bar,
      2 => Icons.wifi_2_bar,
      _ => Icons.wifi,
    },
    accent: network.link == ConnectionLink.connected,
    title: network.ssid,
    subtitle: [
      strings.connectionLink(network.link) ??
          strings.text(
            entry.isBlocked
                ? 'Needs a login: not supported'
                : network.saved
                ? 'Saved'
                : network.security == WifiSecurity.open
                ? 'Open network'
                : 'Secured network',
          ),
      if (network.band != WifiBand.automatic) strings.text(network.band.label),
      if (network.stays) 'Borne figée',
    ].join(' · '),
  ),
  BluetoothEntry(:final device, :final busy) => (
    icon: device.isGamepad
        ? Icons.sports_esports
        : device.connected
        ? Icons.bluetooth_connected_rounded
        : Icons.bluetooth_rounded,
    accent: device.connected,
    title: device.name.isEmpty ? device.address : device.name,
    subtitle: busy
        ? strings.text('In progress…')
        : _bluetoothStatus(device, strings),
  ),
  TunnelEntry(:final tunnel) => (
    icon: Icons.vpn_key_rounded,
    accent: tunnel.link == ConnectionLink.connected,
    title: tunnel.name,
    subtitle: strings.connectionLink(tunnel.link) ?? strings.text('Turned off'),
  ),
};

String _bluetoothStatus(BluetoothDevice device, AppStrings strings) {
  if (!device.connected) {
    return strings.text(device.paired ? 'Saved' : 'Available');
  }
  final connected = strings.connectionLink(ConnectionLink.connected)!;
  final battery = device.batteryPercent;
  return battery == null ? connected : '$connected · $battery %';
}

class _ConnectionIconBadge extends StatelessWidget {
  const _ConnectionIconBadge({required this.icon, required this.active});

  final IconData icon;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final size = style.settings.thumbnailSize * .72;
    return Container(
      width: size,
      height: size,
      decoration: active
          ? surfaces.consoleCardActive(
              focused: false,
              borderRadius: style.radii.borderSm,
            )
          : surfaces.consoleCoverFallback.copyWith(
              borderRadius: style.radii.borderSm,
            ),
      child: Icon(
        icon,
        size: surfaces.consoleIconSize,
        color: active ? colors.accent : colors.muted,
      ),
    );
  }
}
