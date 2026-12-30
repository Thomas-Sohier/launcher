// The lists of Settings › Connections: Wi-Fi networks, Bluetooth devices,
// WireGuard tunnels.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/bluetooth/presentation/bluetooth_device_icon.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/console_list_card_row.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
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
    return GroupedListPage.cards(
      fixedNav: fixedNav,
      storageKey: 'settings-connections-${list.name}',
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsBreadcrumb(
            parent: strings.text('Connections'),
            title: strings.text(list.title),
          ),
          SizedBox(height: context.style.surfaces.consoleSectionGap),
        ],
      ),
      rows: [for (var i = 0; i < entries.length; i++) i],
      extent: context.style.settings.libraryRowExtent,
      empty: _empty(entries, strings),
      line: (index, {required focused}) {
        final entry = entries[index];
        final (:icon, :accent, :title, :subtitle) = _describe(entry, strings);
        if (entry case TunnelEntry(:final tunnel)) {
          final isActive = tunnel.link == ConnectionLink.connected;
          final actionLabel = connectionActionLabel(entry);
          final statusText =
              strings.connectionLink(tunnel.link) ?? strings.text('Turned off');
          return ConsoleListCardRow(
            leading: _ConnectionIconBadge(
              icon: isActive ? LucideIcons.shieldCheck : LucideIcons.shield,
              active: isActive,
            ),
            title: tunnel.name,
            subtitle: [if (!isActive) statusText, ?tunnel.address].join(' · '),
            badgeText: isActive ? statusText : null,
            trailing: focused
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (actionLabel != null)
                        ControllerHint(
                          button: 'A',
                          label: strings.text(actionLabel),
                        ),
                      if (entry.canForget) ...[
                        SizedBox(width: context.style.settings.footerHintGap),
                        ControllerHint(
                          button: 'Y',
                          label: strings.text('Forget'),
                        ),
                      ],
                    ],
                  )
                : null,
            active: isActive,
            selected: focused,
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
                  LucideIcons.lock,
                  size: context.style.connections.rowLockSize,
                  color: context.style.colors.textSubtle,
                )
              : null,
          active: isWifiActive || isBtActive,
          selected: focused,
          navigates: entry is WifiEntry && entry.hasPage,
        );
      },
    );
  }

  /// Shown under the rows while the list holds nothing but its command.
  Widget? _empty(List<ConnectionEntry> entries, AppStrings strings) {
    final icon = switch (list) {
      ConnectionList.wifi => LucideIcons.wifiOff,
      ConnectionList.bluetooth => LucideIcons.bluetoothOff,
      ConnectionList.wireGuard => LucideIcons.shieldOff,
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
      ConnectionCommand.turnOnBluetooth => LucideIcons.power,
      ConnectionCommand.scanWifi ||
      ConnectionCommand.scanBluetooth => LucideIcons.search,
      ConnectionCommand.stopBluetoothScan => LucideIcons.square,
      ConnectionCommand.importTunnel => LucideIcons.plus,
      ConnectionCommand.importFromPhone => LucideIcons.qrCode,
    },
    accent: true,
    title: strings.text(command.label),
    subtitle: null,
  ),
  WifiEntry(:final network) => (
    icon: switch (network.bars) {
      1 => LucideIcons.wifiLow,
      2 => LucideIcons.wifiHigh,
      _ => LucideIcons.wifi,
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
      if (network.stays) strings.text('Pinned AP'),
    ].join(' · '),
  ),
  BluetoothEntry(:final device, :final busy) => (
    icon: bluetoothDeviceIcon(device),
    accent: device.connected,
    title: device.name.isEmpty ? device.address : device.name,
    subtitle: busy
        ? strings.text('In progress…')
        : _bluetoothStatus(device, strings),
  ),
  TunnelEntry(:final tunnel) => (
    icon: LucideIcons.keyRound,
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
    final size = style.connections.iconBadgeSize;
    return Container(
      width: size,
      height: size,
      decoration: active
          ? surfaces.consoleCardActive(
              focused: false,
              borderRadius: style.radii.borderSm,
            )
          : surfaces.consoleIconBadge(borderRadius: style.radii.borderSm),
      child: Icon(
        icon,
        size: surfaces.consoleIconSize,
        color: active ? colors.accent : colors.muted,
      ),
    );
  }
}
