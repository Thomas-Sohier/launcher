import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';

/// A WireGuard tunnel the machine knows.
@immutable
class WireGuardTunnel {
  const WireGuardTunnel({
    required this.id,
    required this.name,
    this.address,
    this.link = ConnectionLink.disconnected,
  });

  final String id;
  final String name;

  /// Of this machine in the tunnel; null when not known.
  final String? address;
  final ConnectionLink link;

  bool get isUp => link != ConnectionLink.disconnected;

  WireGuardTunnel withLink(ConnectionLink link) =>
      WireGuardTunnel(id: id, name: name, address: address, link: link);

  @override
  bool operator ==(Object other) =>
      other is WireGuardTunnel &&
      other.id == id &&
      other.name == name &&
      other.address == address &&
      other.link == link;

  @override
  int get hashCode => Object.hash(id, name, address, link);
}

@immutable
sealed class WireGuardState {
  const WireGuardState();

  /// None while unavailable.
  List<WireGuardTunnel> get tunnels;
}

/// Nothing here manages tunnels.
final class WireGuardUnavailable extends WireGuardState {
  const WireGuardUnavailable();

  @override
  List<WireGuardTunnel> get tunnels => const [];

  @override
  bool operator ==(Object other) => other is WireGuardUnavailable;

  @override
  int get hashCode => (WireGuardUnavailable).hashCode;
}

final class WireGuardReady extends WireGuardState {
  const WireGuardReady(this.tunnels);

  @override
  final List<WireGuardTunnel> tunnels;

  @override
  bool operator ==(Object other) =>
      other is WireGuardReady && listEquals(other.tunnels, tunnels);

  @override
  int get hashCode => Object.hashAll(tunnels);
}
