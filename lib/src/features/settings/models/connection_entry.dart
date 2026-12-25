// The rows of the three connection lists of Settings › Connections: Wi-Fi
// networks, Bluetooth devices and WireGuard tunnels.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';

enum ConnectionList {
  wifi('Wi-Fi networks'),
  bluetooth('Bluetooth devices'),
  wireGuard('WireGuard');

  const ConnectionList(this.title);

  /// AppStrings key, also the label of the row that opens the list.
  final String title;
}

/// What the first row of a list does.
enum ConnectionCommand {
  turnOnWifi('Turn on Wi-Fi'),
  scanWifi('Search for networks'),
  turnOnBluetooth('Turn on Bluetooth'),
  scanBluetooth('Search for devices'),
  stopBluetoothScan('Stop searching'),
  importTunnel('Import a configuration…'),
  importFromPhone('Import from a phone…');

  const ConnectionCommand(this.label);

  final String label;
}

@immutable
sealed class ConnectionEntry {
  const ConnectionEntry();

  /// Same for the same network, device or tunnel, whatever changed in it.
  Object get key;

  /// The machine remembers it.
  bool get canForget => false;
}

final class CommandEntry extends ConnectionEntry {
  const CommandEntry(this.command);

  final ConnectionCommand command;

  @override
  Object get key => command;

  @override
  bool operator ==(Object other) =>
      other is CommandEntry && other.command == command;

  @override
  int get hashCode => command.hashCode;
}

final class WifiEntry extends ConnectionEntry {
  const WifiEntry(this.network);

  final WifiNetwork network;

  @override
  Object get key => network.ssid;

  @override
  bool get canForget => network.saved;

  /// It has a page of its own.
  bool get hasPage => network.saved;

  /// A opens its page; on another network, A joins it.
  bool get opensPage => hasPage && network.link != ConnectionLink.disconnected;

  /// Joining it needs a setup this launcher does not offer.
  bool get isBlocked =>
      network.security == WifiSecurity.unsupported && !network.saved;

  @override
  bool operator ==(Object other) =>
      other is WifiEntry && other.network == network;

  @override
  int get hashCode => network.hashCode;
}

final class BluetoothEntry extends ConnectionEntry {
  const BluetoothEntry(this.device, {this.busy = false});

  final BluetoothDevice device;

  /// Pairing, connecting or disconnecting.
  final bool busy;

  @override
  Object get key => device.address;

  @override
  bool get canForget => device.paired && !busy;

  @override
  bool operator ==(Object other) =>
      other is BluetoothEntry && other.device == device && other.busy == busy;

  @override
  int get hashCode => Object.hash(device, busy);
}

final class TunnelEntry extends ConnectionEntry {
  const TunnelEntry(this.tunnel);

  final WireGuardTunnel tunnel;

  @override
  Object get key => tunnel.id;

  @override
  bool get canForget => true;

  @override
  bool operator ==(Object other) =>
      other is TunnelEntry && other.tunnel == tunnel;

  @override
  int get hashCode => tunnel.hashCode;
}

/// None when the machine cannot manage them.
List<ConnectionEntry> wifiEntries(WifiState state) => switch (state) {
  WifiUnavailable() => const [],
  WifiOff() => const [CommandEntry(ConnectionCommand.turnOnWifi)],
  WifiReady(:final networks) => [
    const CommandEntry(ConnectionCommand.scanWifi),
    for (final network in networks) WifiEntry(network),
  ],
};

/// None when the machine cannot manage them.
List<ConnectionEntry> bluetoothEntries(BluetoothState state) => switch (state) {
  BluetoothUnavailable() || BluetoothError() => const [],
  BluetoothPoweredOff() => const [
    CommandEntry(ConnectionCommand.turnOnBluetooth),
  ],
  BluetoothReady(:final devices, :final scanning, :final busyAddress) => [
    CommandEntry(
      scanning
          ? ConnectionCommand.stopBluetoothScan
          : ConnectionCommand.scanBluetooth,
    ),
    for (final device in devices)
      BluetoothEntry(device, busy: device.address == busyAddress),
  ],
};

/// None when the machine cannot manage them.
List<ConnectionEntry> tunnelEntries(WireGuardState state) => switch (state) {
  WireGuardUnavailable() => const [],
  WireGuardReady(:final tunnels) => [
    const CommandEntry(ConnectionCommand.importTunnel),
    const CommandEntry(ConnectionCommand.importFromPhone),
    for (final tunnel in tunnels) TunnelEntry(tunnel),
  ],
};

/// What A does on [entry] (AppStrings key); null when nothing.
String? connectionActionLabel(ConnectionEntry entry) => switch (entry) {
  CommandEntry(command: ConnectionCommand.importTunnel) => 'Choose',
  CommandEntry() => 'Run',
  WifiEntry(isBlocked: true) || BluetoothEntry(busy: true) => null,
  WifiEntry(:final opensPage) => opensPage ? 'Details' : 'Connect',
  TunnelEntry(:final tunnel) => _toggleLabel(tunnel.link),
  BluetoothEntry(:final device) =>
    device.connected
        ? 'Disconnect'
        : device.paired
        ? 'Connect'
        : 'Pair & connect',
};

String _toggleLabel(ConnectionLink link) =>
    link == ConnectionLink.disconnected ? 'Connect' : 'Disconnect';
