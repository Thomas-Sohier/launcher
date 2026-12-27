// The networks and devices laid out on the Connections page itself. The schema
// keeps a fixed number of places for them ([HubSlot]); only those holding
// something are shown and walked. The whole lists are one page further.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/settings/models/connection_entry.dart';

enum HubList { networkInUse, nearbyNetworks, bluetoothDevices }

/// Place [index] of [list] on the Connections page.
@immutable
class HubSlot {
  const HubSlot(this.list, [this.index = 0]);

  /// Places kept for each list.
  static const nearbyNetworks = 6;
  static const bluetoothDevices = 6;

  final HubList list;
  final int index;

  @override
  bool operator ==(Object other) =>
      other is HubSlot && other.list == list && other.index == index;

  @override
  int get hashCode => Object.hash(list, index);
}

@immutable
class ConnectionsHub {
  const ConnectionsHub({
    this.inUse,
    this.nearby = const [],
    this.devices = const [],
  });

  factory ConnectionsHub.of(WifiState wifi, BluetoothState bluetooth) {
    final networks = wifiEntries(wifi).whereType<WifiEntry>().toList();
    final inUse = networks
        .where((entry) => entry.network.link != ConnectionLink.disconnected)
        .firstOrNull;
    return ConnectionsHub(
      inUse: inUse,
      nearby: List.unmodifiable(
        networks.where((entry) => entry != inUse).take(HubSlot.nearbyNetworks),
      ),
      devices: List.unmodifiable(
        bluetoothEntries(
          bluetooth,
        ).whereType<BluetoothEntry>().take(HubSlot.bluetoothDevices),
      ),
    );
  }

  /// The network being used or joined.
  final WifiEntry? inUse;
  final List<WifiEntry> nearby;
  final List<BluetoothEntry> devices;

  /// What [slot] holds; null when its place is empty.
  ConnectionEntry? operator [](HubSlot slot) => switch (slot.list) {
    HubList.networkInUse => inUse,
    HubList.nearbyNetworks => nearby.elementAtOrNull(slot.index),
    HubList.bluetoothDevices => devices.elementAtOrNull(slot.index),
  };

  @override
  bool operator ==(Object other) =>
      other is ConnectionsHub &&
      other.inUse == inUse &&
      listEquals(other.nearby, nearby) &&
      listEquals(other.devices, devices);

  @override
  int get hashCode =>
      Object.hash(inUse, Object.hashAll(nearby), Object.hashAll(devices));
}
