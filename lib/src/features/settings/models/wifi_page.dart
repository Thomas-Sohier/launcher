// The page of a saved network: Settings › Connections › Wi-Fi networks › name.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';

/// Its rows, in order: what can be done, then what there is to know.
enum WifiPageItem {
  link,
  band,
  forget,
  signal,
  frequency,
  speed,
  security,
  address,
  gateway,
  dns,
  hardwareAddress,
}

@immutable
class WifiPage {
  const WifiPage(this.network, [this.details = const WifiDetails()]);

  final WifiNetwork network;
  final WifiDetails details;

  /// A reading that is not known has no row.
  List<WifiPageItem> get items => [
    WifiPageItem.link,
    if (network.canChooseBand) WifiPageItem.band,
    WifiPageItem.forget,
    if (details.signalPercent != null) WifiPageItem.signal,
    if (details.frequencyMhz != null) WifiPageItem.frequency,
    if (details.speedMbps != null) WifiPageItem.speed,
    if (details.protection != null) WifiPageItem.security,
    if (details.address != null) WifiPageItem.address,
    if (details.gateway != null) WifiPageItem.gateway,
    if (details.dns.isNotEmpty) WifiPageItem.dns,
    if (details.hardwareAddress != null) WifiPageItem.hardwareAddress,
  ];

  /// What A does on [item] (AppStrings key); null on a reading.
  String? actionLabel(WifiPageItem? item) => switch (item) {
    WifiPageItem.link =>
      network.link == ConnectionLink.disconnected ? 'Connect' : 'Disconnect',
    WifiPageItem.band => 'Choose',
    WifiPageItem.forget => 'Forget',
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is WifiPage && other.network == network && other.details == details;

  @override
  int get hashCode => Object.hash(network, details);
}
