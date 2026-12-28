import 'package:launcher_network/src/wifi_state.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:meta/meta.dart';

/// How a network protects what goes through it.
enum WifiProtection {
  open('Open network'),
  enhancedOpen('Enhanced Open'),
  wep('WEP'),
  wpa('WPA'),
  wpa2('WPA2'),
  wpa2Wpa3('WPA2/WPA3'),
  wpa3('WPA3'),
  enterprise('Enterprise (802.1X)');

  const WifiProtection(this.label);

  /// AppStrings key.
  final String label;
}

/// What the page of a network tells about it. Null: not known, or only known
/// while the network is in use.
@immutable
class WifiDetails {
  const WifiDetails({
    this.signalPercent,
    this.band,
    this.frequencyMhz,
    this.channel,
    this.speedMbps,
    this.protection,
    this.address,
    this.gateway,
    this.dns = const [],
    this.accessPoint,
    this.hardwareAddress,
  });

  final int? signalPercent;

  /// The band of the access point in use, else of the strongest one.
  final WifiBand? band;
  final int? frequencyMhz;
  final int? channel;
  final int? speedMbps;
  final WifiProtection? protection;

  /// Of this machine on the network (IPv4).
  final String? address;
  final String? gateway;
  final List<String> dns;

  /// BSSID of the access point in use, else of the strongest one.
  final String? accessPoint;

  /// Of this machine's adapter.
  final String? hardwareAddress;

  @override
  bool operator ==(Object other) =>
      other is WifiDetails &&
      other.signalPercent == signalPercent &&
      other.band == band &&
      other.frequencyMhz == frequencyMhz &&
      other.channel == channel &&
      other.speedMbps == speedMbps &&
      other.protection == protection &&
      other.address == address &&
      other.gateway == gateway &&
      valueListEquals(other.dns, dns) &&
      other.accessPoint == accessPoint &&
      other.hardwareAddress == hardwareAddress;

  @override
  int get hashCode => Object.hash(
    signalPercent,
    band,
    frequencyMhz,
    channel,
    speedMbps,
    protection,
    address,
    gateway,
    Object.hashAll(dns),
    accessPoint,
    hardwareAddress,
  );
}
