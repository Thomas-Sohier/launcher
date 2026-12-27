// The page of a saved network: Settings › Connections › Wi-Fi networks › name.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';

/// Its rows, in the order they are displayed.
enum WifiPageItem {
  link,
  band,
  stays,

  /// Why to stay on one access point, folded or not.
  help,
  signal,
  frequency,
  speed,
  security,
  address,
  gateway,
  dns,
  accessPoint,
  hardwareAddress,
  autoConnect,
  reconnect,
  forget;

  /// Something to read rather than to press.
  bool get isReading => index >= signal.index && index <= hardwareAddress.index;
}

@immutable
class WifiPage {
  const WifiPage(
    this.network, {
    this.details = const WifiDetails(),
    this.helpOpen = false,
  });

  final WifiNetwork network;
  final WifiDetails details;

  /// The explanation of [WifiPageItem.help] is unfolded.
  final bool helpOpen;

  /// A reading that is not known has no row.
  List<WifiPageItem> get items => [
    WifiPageItem.link,
    if (network.canChooseBand) WifiPageItem.band,
    WifiPageItem.stays,
    WifiPageItem.help,
    if (details.signalPercent != null) WifiPageItem.signal,
    if (details.frequencyMhz != null) WifiPageItem.frequency,
    if (details.speedMbps != null) WifiPageItem.speed,
    if (details.protection != null) WifiPageItem.security,
    if (details.address != null) WifiPageItem.address,
    if (details.gateway != null) WifiPageItem.gateway,
    if (details.dns.isNotEmpty) WifiPageItem.dns,
    if (details.accessPoint != null) WifiPageItem.accessPoint,
    if (details.hardwareAddress != null) WifiPageItem.hardwareAddress,
    WifiPageItem.autoConnect,
    WifiPageItem.reconnect,
    WifiPageItem.forget,
  ];

  /// Why [item] does nothing now (AppStrings key); null when it works.
  String? unavailable(WifiPageItem? item) =>
      item == WifiPageItem.reconnect &&
          network.link == ConnectionLink.disconnected
      ? 'Connect to this network first'
      : null;

  /// What A does on [item] (AppStrings key); null on a reading.
  String? actionLabel(WifiPageItem? item) => switch (item) {
    _ when unavailable(item) != null => null,
    WifiPageItem.link =>
      network.link == ConnectionLink.disconnected ? 'Connect' : 'Disconnect',
    WifiPageItem.band => 'Choose',
    WifiPageItem.stays || WifiPageItem.autoConnect => 'Change',
    WifiPageItem.help => helpOpen ? 'Hide' : 'Show',
    WifiPageItem.reconnect => 'Run',
    WifiPageItem.forget => 'Forget',
    _ => null,
  };

  /// What + explains about [item].
  HelpBubbleState? help(WifiPageItem? item) => switch (item) {
    WifiPageItem.stays => const HelpBubbleState(
      'Stay on this access point',
      [
        'A network often has several access points: one per band, or one per repeater. The machine regularly looks for a better one, and may change on its own.',
        'While you play or stream, that search can cause stutters and the change can cut the connection. With some Wi-Fi chips, such as the MT7922 of the Legion Go, the Wi-Fi can even stay blocked until a restart.',
        'Turned on, the machine keeps the access point in use and no longer looks for another.',
      ],
      note:
          'Turn it off if you move to another room or change your router: no other access point will take over.',
    ),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is WifiPage &&
      other.network == network &&
      other.details == details &&
      other.helpOpen == helpOpen;

  @override
  int get hashCode => Object.hash(network, details, helpOpen);
}
