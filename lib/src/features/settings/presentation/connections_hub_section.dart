// Settings › Connections: radios, network in use, networks nearby, WireGuard
// and Bluetooth devices. Every control is a row of the schema; the networks
// and devices take its places ([HubSlot]).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/connection_widgets.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class ConnectionsHubSection extends ConsumerWidget {
  const ConnectionsHubSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = SettingsRowsScope.of(context);
    final preview = scope.preview;
    final strings = context.launcher.strings;
    final surfaces = context.style.surfaces;
    if (preview == null) ref.watch(connectionsHubCursorProvider);
    final hub = preview != null
        ? ConnectionsHub.of(preview.view.wifi, preview.view.bluetooth)
        : ref.watch(connectionsHubProvider);
    final (:wifi, :wifiReady, :bluetooth, :airplane) = preview != null
        ? _radios(preview.view)
        : ref.watch(settingsViewProvider.select(_radios));

    final rowGap = SizedBox(height: surfaces.consoleRowGap);
    final sectionGap = SizedBox(height: surfaces.consoleSectionGap);
    final divider = [sectionGap, const Rule(), sectionGap];
    Widget heading(SettingsRowId id) => SettingsSectionLabel(scope.row(id));
    Widget slot(HubSlot slot, SettingsRowBuilder builder) => SettingsRow.of(
      scope.rows.firstWhere((row) => row.slot == slot),
      builder: builder,
    );
    Widget pair(Widget left, Widget right) => Row(
      children: [
        Expanded(child: left),
        SizedBox(width: surfaces.consoleRowGap),
        Expanded(child: right),
      ],
    );
    Widget tile(
      SettingsRowId id, {
      required IconData icon,
      required String on,
      bool cut = false,
    }) => Expanded(
      child: SettingsRow(
        id,
        builder: (_, row) => ConsoleQuickTile(
          icon: icon,
          label: row.label,
          statusLabel: cut
              ? strings.text('Cut')
              : row.on ?? false
              ? on
              : strings.text('Inactive'),
          active: !cut && (row.on ?? false),
          focused: row.focused,
          disabledReason: row.disabledReason,
        ),
      ),
    );

    final connected = hub.devices.where((e) => e.device.connected).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(SettingsRowId.wireless),
        rowGap,
        Row(
          children: [
            tile(
              SettingsRowId.wifi,
              icon: wifi && !airplane ? LucideIcons.wifi : LucideIcons.wifiOff,
              cut: airplane,
              on: switch (hub.inUse) {
                WifiEntry(:final network)
                    when network.link == ConnectionLink.connected =>
                  network.ssid,
                _ => strings.text('Active'),
              },
            ),
            SizedBox(width: surfaces.consoleRowGap),
            tile(
              SettingsRowId.bluetooth,
              icon: LucideIcons.bluetooth,
              cut: airplane,
              on: connected == 0
                  ? strings.text('Active')
                  : strings.devicesConnected(connected),
            ),
            SizedBox(width: surfaces.consoleRowGap),
            tile(
              SettingsRowId.airplane,
              icon: LucideIcons.plane,
              on: strings.text('Active'),
            ),
          ],
        ),
        sectionGap,
        Row(
          children: [
            Expanded(child: heading(SettingsRowId.networksNearby)),
            const SettingsRow(
              SettingsRowId.refreshNetworks,
              builder: _refreshButton,
            ),
          ],
        ),
        rowGap,
        if (hub.inUse case final entry?) ...[
          slot(
            const HubSlot(HubList.networkInUse),
            (_, row) =>
                _NetworkInUseCard(network: entry.network, focused: row.focused),
          ),
          if (hub.nearby.isNotEmpty) rowGap,
        ],
        if (hub.nearby.isNotEmpty)
          DecoratedBox(
            decoration: context.style.connections.listCard,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, entry) in hub.nearby.indexed)
                  slot(
                    HubSlot(HubList.nearbyNetworks, index),
                    (context, row) => GroupedLine(
                      padding: context.style.connections.linePadding,
                      first: index == 0,
                      last: index == hub.nearby.length - 1,
                      focused: row.focused,
                      child: _NearbyNetwork(entry),
                    ),
                  ),
              ],
            ),
          )
        else if (hub.inUse == null)
          CardMessage(
            strings.text(
              airplane
                  ? 'Airplane mode is turned on. Turn it off to show Wi-Fi networks.'
                  : wifiReady
                  ? 'No Wi-Fi networks in range.'
                  : wifi
                  ? 'No Wi-Fi adapter detected or NetworkManager inactive.'
                  : 'Wi-Fi is turned off. Turn it on above to list networks in range.',
            ),
          ),
        ...divider,
        heading(SettingsRowId.wireGuardVpn),
        rowGap,
        const SettingsRow(SettingsRowId.wireGuard, builder: _tunnelRow),
        rowGap,
        pair(
          const SettingsRow(SettingsRowId.importTunnel),
          const SettingsRow(SettingsRowId.importTunnelFromPhone),
        ),
        ...divider,
        heading(SettingsRowId.bluetoothPeripherals),
        rowGap,
        if (hub.devices.isNotEmpty)
          DecoratedBox(
            decoration: context.style.connections.listCard,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, entry) in hub.devices.indexed)
                  slot(
                    HubSlot(HubList.bluetoothDevices, index),
                    (context, row) => GroupedLine(
                      padding: context.style.connections.linePadding,
                      first: index == 0,
                      last: index == hub.devices.length - 1,
                      focused: row.focused,
                      child: _Device(entry),
                    ),
                  ),
              ],
            ),
          )
        else if (bluetooth && !airplane)
          CardMessage(strings.text('No saved Bluetooth devices.'))
        else
          Text(
            strings.text(
              airplane
                  ? 'Airplane mode is turned on. Turn it off to use Bluetooth.'
                  : 'Turn on Bluetooth above to manage your controllers and headsets.',
            ),
            style: context.style.text.consoleMessage,
          ),
        ...divider,
        heading(SettingsRowId.fullLists),
        for (final id in const [
          SettingsRowId.wifiNetworks,
          SettingsRowId.bluetoothDevices,
          SettingsRowId.wireGuardTunnels,
        ]) ...[rowGap, SettingsRow(id)],
      ],
    );
  }
}

/// What the page says of the radios.
({bool wifi, bool wifiReady, bool bluetooth, bool airplane}) _radios(
  SettingsView view,
) => (
  wifi: view.radios.wifi ?? view.wifi is WifiReady,
  wifiReady: view.wifi is WifiReady,
  bluetooth: view.radios.bluetooth ?? false,
  airplane: view.radios.airplane ?? false,
);

Widget _refreshButton(BuildContext context, SettingsRowState row) {
  final style = context.style;
  final connections = style.connections;
  return Opacity(
    opacity: row.disabledReason == null
        ? 1
        : style.surfaces.consoleDisabledOpacity,
    child: Container(
      padding: connections.headingButtonPadding,
      decoration: connections.headingButton(focused: row.focused),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            LucideIcons.refreshCw,
            size: connections.metaIconSize,
            color: style.colors.segmentInactiveText,
          ),
          SizedBox(width: connections.metaGap),
          Text(row.label, style: connections.headingButtonLabel),
        ],
      ),
    ),
  );
}

Widget _tunnelRow(BuildContext context, SettingsRowState row) => Consumer(
  builder: (context, ref, _) {
    final preview = SettingsRowsScope.of(context).preview;
    final strings = context.launcher.strings;
    WireGuardTunnel? tunnelUp(SettingsView view) =>
        view.wireGuard.tunnels.where((tunnel) => tunnel.isUp).firstOrNull;
    final tunnel = preview != null
        ? tunnelUp(preview.view)
        : ref.watch(settingsViewProvider.select(tunnelUp));
    final active = tunnel != null && row.disabledReason == null;
    return ConsoleWireGuardRow(
      icon: active ? LucideIcons.shieldCheck : LucideIcons.shield,
      title: row.label,
      statusLabel: strings.text(active ? 'Active' : 'Inactive'),
      subtitle: active
          ? [tunnel.name, ?tunnel.address].join(' · ')
          : row.disabledReason ?? strings.text('No tunnel connected'),
      tunnelLabel: row.disabledReason == null ? row.value : '—',
      active: active,
      disabled: row.disabledReason != null,
      focused: row.focused,
      onPrev: row.stepBy(-1),
      onNext: row.stepBy(1),
    );
  },
);

/// The network being used or joined: A opens its page.
class _NetworkInUseCard extends ConsumerWidget {
  const _NetworkInUseCard({required this.network, required this.focused});

  final WifiNetwork network;
  final bool focused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = SettingsRowsScope.of(context).preview;
    final details = preview != null
        ? preview.wifiPage?.details ?? const WifiDetails()
        : ref.watch(wifiDetailsProvider(network.ssid));
    final style = context.style;
    final connections = style.connections;
    final strings = context.launcher.strings;
    final forced = network.band != WifiBand.automatic;
    final band = details.band ?? (forced ? network.band : null);
    return Container(
      padding: connections.activeCardPadding,
      decoration: connections.activeCard(focused: focused),
      child: Row(
        children: [
          Container(
            width: connections.activeBadgeSize,
            height: connections.activeBadgeSize,
            decoration: connections.activeBadge,
            child: Icon(
              LucideIcons.wifi,
              size: connections.iconSize,
              color: style.colors.accent,
            ),
          ),
          SizedBox(width: connections.columnGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        network.ssid,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.applicationTitle,
                      ),
                    ),
                    SizedBox(width: connections.titleGap),
                    Text(
                      strings.connectionLink(network.link) ?? '',
                      style: connections.status,
                    ),
                  ],
                ),
                DottedLine([
                  if (band != null)
                    Text(
                      '${strings.text(band.label)} '
                      '(${strings.text(forced ? 'Fixed' : 'Auto')})',
                      style: connections.activeFigure,
                    ),
                  if (details.speedMbps case final speed?)
                    Text(
                      strings.linkSpeed(speed),
                      style: connections.activeFigure,
                    ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (network.stays) ...[
                        Icon(
                          LucideIcons.pin,
                          size: connections.metaIconSize,
                          color: style.colors.accent,
                        ),
                        SizedBox(width: connections.metaIconGap),
                      ],
                      Text(
                        strings.text(network.stays ? 'Pinned AP' : 'Auto AP'),
                        style: connections.activeMeta,
                      ),
                    ],
                  ),
                ]),
              ],
            ),
          ),
          SizedBox(width: connections.columnGap),
          Container(
            padding: connections.buttonPadding,
            decoration: connections.button,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  strings.text('Details & AP'),
                  style: connections.buttonLabel,
                ),
                SizedBox(width: connections.metaIconGap),
                Icon(
                  LucideIcons.chevronRight,
                  size: connections.buttonIconSize,
                  color: style.colors.accentOn,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A connects to it; a saved one also has a page (X).
class _NearbyNetwork extends StatelessWidget {
  const _NearbyNetwork(this.entry);

  final WifiEntry entry;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final connections = style.connections;
    final strings = context.launcher.strings;
    final network = entry.network;
    final bands = _bands(network);
    return Row(
      children: [
        Icon(
          LucideIcons.wifi,
          size: connections.iconSize,
          color: connections.signal(
            network.signalPercent ?? network.bars * 100 ~/ 3,
          ),
        ),
        SizedBox(width: connections.columnGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      network.ssid,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowLabel,
                    ),
                  ),
                  if (network.security != WifiSecurity.open) ...[
                    SizedBox(width: connections.titleGap),
                    Icon(
                      LucideIcons.lock,
                      size: connections.lockSize,
                      color: style.colors.textSubtle,
                    ),
                  ],
                ],
              ),
              DottedLine([
                Text(
                  strings.connectionLink(network.link) ??
                      strings.text(
                        entry.isBlocked
                            ? 'Login required'
                            : network.saved
                            ? 'Saved'
                            : 'In range',
                      ),
                  style: style.text.consoleRowDescription,
                ),
                if (bands != null)
                  Text(bands, style: style.text.applicationFigure),
                if (network.signalPercent case final percent?)
                  Text('$percent %', style: style.text.applicationFigure),
                if (network.stays)
                  Text(
                    strings.text('Pinned AP'),
                    style: style.text.consoleRowDescription.copyWith(
                      color: style.colors.accent,
                    ),
                  ),
              ]),
            ],
          ),
        ),
        if (!entry.isBlocked) _Pill(strings.text('Connect')),
        if (entry.hasPage) ...[
          SizedBox(width: connections.pillGap),
          SizedBox.square(
            dimension: style.surfaces.consoleChevronBox,
            child: Icon(
              LucideIcons.chevronRight,
              size: style.surfaces.consoleChevronSize,
              color: style.colors.rowDescription,
            ),
          ),
        ],
      ],
    );
  }
}

/// `2.4 / 5 GHz`: the bands it was seen on; null when they are not known.
String? _bands(WifiNetwork network) {
  final names = [
    if (network.seenBands.contains(WifiBand.ghz2)) '2.4',
    if (network.seenBands.contains(WifiBand.ghz5)) '5',
    if (network.seenBands.contains(WifiBand.ghz6)) '6',
  ];
  return names.isEmpty ? null : '${names.join(' / ')} GHz';
}

class _Device extends StatelessWidget {
  const _Device(this.entry);

  final BluetoothEntry entry;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final connections = style.connections;
    final strings = context.launcher.strings;
    final device = entry.device;
    final connected = strings.connectionLink(ConnectionLink.connected)!;
    return Row(
      children: [
        Icon(
          LucideIcons.radio,
          size: connections.iconSize,
          color: device.connected
              ? style.colors.accent
              : style.colors.rowChevron,
        ),
        SizedBox(width: connections.columnGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                device.name.isEmpty ? device.address : device.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleRowLabel,
              ),
              DottedLine([
                Text(
                  entry.busy
                      ? strings.text('In progress…')
                      : device.connected
                      ? connected
                      : device.paired
                      ? strings.devicePaired
                      : strings.text('Available'),
                  style: style.text.consoleRowDescription,
                ),
                if (device.batteryPercent case final percent?)
                  Text('$percent %', style: style.text.applicationFigure),
              ]),
            ],
          ),
        ),
        _Pill(
          entry.busy
              ? '…'
              : device.connected
              ? connected
              : strings.text('Connect'),
          active: device.connected,
        ),
      ],
    );
  }
}

/// What A does on the line, at its end.
class _Pill extends StatelessWidget {
  const _Pill(this.label, {this.active = false});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final style = context.style.connections;
    return Container(
      padding: style.pillPadding,
      decoration: style.pill(active: active),
      child: Text(label, style: style.pillLabel(active: active)),
    );
  }
}
