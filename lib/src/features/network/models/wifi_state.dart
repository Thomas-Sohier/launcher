import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';

/// What joining a network asks for.
enum WifiSecurity {
  open,

  /// WPA2 or WPA3 with a shared password.
  password,

  /// A login (802.1X) or WEP: only a connection saved elsewhere can join it.
  unsupported,
}

/// A network in range; the access points sharing a name are one.
@immutable
class WifiNetwork {
  const WifiNetwork({
    required this.ssid,
    this.bars = 3,
    this.security = WifiSecurity.password,
    this.saved = false,
    this.link = ConnectionLink.disconnected,
  });

  final String ssid;

  /// Signal, from 1 to 3 like the status bar icon.
  final int bars;
  final WifiSecurity security;

  /// The machine keeps its password.
  final bool saved;
  final ConnectionLink link;

  @override
  bool operator ==(Object other) =>
      other is WifiNetwork &&
      other.ssid == ssid &&
      other.bars == bars &&
      other.security == security &&
      other.saved == saved &&
      other.link == link;

  @override
  int get hashCode => Object.hash(ssid, bars, security, saved, link);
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
      other is WifiReady && listEquals(other.networks, networks);

  @override
  int get hashCode => Object.hashAll(networks);
}
