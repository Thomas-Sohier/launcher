import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:meta/meta.dart';

/// What joining a network asks for.
enum WifiSecurity {
  open,

  /// WPA2 or WPA3 with a shared password.
  password,

  /// A login (802.1X) or WEP: only a connection saved elsewhere can join it.
  unsupported,
}

/// The frequencies a saved network is kept on.
enum WifiBand {
  /// The machine picks, and may change on the way.
  automatic('Automatic'),
  ghz2('2.4 GHz'),
  ghz5('5 GHz'),
  ghz6('6 GHz');

  const WifiBand(this.label);

  /// AppStrings key.
  final String label;
}

/// A network in range; the access points sharing a name are one.
@immutable
class WifiNetwork {
  const WifiNetwork({
    required this.ssid,
    this.bars = 3,
    this.signalPercent,
    this.security = WifiSecurity.password,
    this.saved = false,
    this.link = ConnectionLink.disconnected,
    this.band = WifiBand.automatic,
    this.bands = const {},
    this.seenBands = const {},
    this.stays = false,
    this.autoConnect = true,
  });

  final String ssid;

  /// Signal, from 1 to 3 like the status bar icon.
  final int bars;

  /// Signal, from 0 to 100; null when not known.
  final int? signalPercent;
  final WifiSecurity security;

  /// The machine keeps its password.
  final bool saved;
  final ConnectionLink link;

  /// What the saved connection is kept on.
  final WifiBand band;

  /// The bands of this machine's adapter. Not only those the network is seen
  /// on: once connected, the others are often out of the last search.
  final Set<WifiBand> bands;

  /// The bands it was seen on by the last search.
  final Set<WifiBand> seenBands;

  /// Kept on a single access point.
  final bool stays;

  /// The machine joins it by itself when in range. Only means something once
  /// saved.
  final bool autoConnect;

  /// Automatic, then the bands of the adapter.
  List<WifiBand> get bandChoices => [
    for (final choice in WifiBand.values)
      if (choice == WifiBand.automatic ||
          choice == band ||
          bands.contains(choice))
        choice,
  ];

  /// With a single band there is nothing to choose, unless one is imposed.
  bool get canChooseBand =>
      saved && (band != WifiBand.automatic || bandChoices.length > 2);

  @override
  bool operator ==(Object other) =>
      other is WifiNetwork &&
      other.ssid == ssid &&
      other.bars == bars &&
      other.signalPercent == signalPercent &&
      other.security == security &&
      other.saved == saved &&
      other.link == link &&
      other.band == band &&
      valueSetEquals(other.bands, bands) &&
      valueSetEquals(other.seenBands, seenBands) &&
      other.stays == stays &&
      other.autoConnect == autoConnect;

  @override
  int get hashCode => Object.hash(
    ssid,
    bars,
    signalPercent,
    security,
    saved,
    link,
    band,
    Object.hashAllUnordered(bands),
    Object.hashAllUnordered(seenBands),
    stays,
    autoConnect,
  );
}

@immutable
sealed class WifiState {
  const WifiState();
}

/// No Wi-Fi adapter, or nothing here that manages it.
final class WifiUnavailable extends WifiState {
  const WifiUnavailable();

  @override
  bool operator ==(Object other) => other is WifiUnavailable;

  @override
  int get hashCode => (WifiUnavailable).hashCode;
}

/// The radio is switched off.
final class WifiOff extends WifiState {
  const WifiOff();

  @override
  bool operator ==(Object other) => other is WifiOff;

  @override
  int get hashCode => (WifiOff).hashCode;
}

final class WifiReady extends WifiState {
  const WifiReady(this.networks);

  final List<WifiNetwork> networks;

  @override
  bool operator ==(Object other) =>
      other is WifiReady && valueListEquals(other.networks, networks);

  @override
  int get hashCode => Object.hashAll(networks);
}
