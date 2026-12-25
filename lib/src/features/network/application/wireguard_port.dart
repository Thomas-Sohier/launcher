// Contract of the WireGuard tunnels: importing a configuration, bringing a
// tunnel up or down.
//
// Platform implementations live next to this file and are selected in
// `providers/network_providers.dart`.

import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_config.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';

/// Every action throws [NetworkException].
abstract interface class WireGuardPort {
  /// The current state when listened to, then each change, whoever made it.
  Stream<WireGuardState> watch();

  Future<void> connect(String id);

  Future<void> disconnect(String id);

  /// Adds the tunnel described by the WireGuard configuration at [path],
  /// named after the file.
  Future<void> importConfig(String path);

  /// Adds the tunnel described by [config], which leaves no file behind.
  Future<void> addTunnel(WireGuardConfig config);

  /// Drops the tunnel and its keys; the imported file is left alone.
  Future<void> forget(String id);

  Future<void> dispose();
}

/// Platforms without a backend.
class UnsupportedWireGuard implements WireGuardPort {
  const UnsupportedWireGuard();

  static const _unavailable = NetworkException(
    'WireGuard cannot be managed on this machine',
  );

  @override
  Stream<WireGuardState> watch() => Stream.value(const WireGuardUnavailable());

  @override
  Future<void> connect(String id) async => throw _unavailable;

  @override
  Future<void> disconnect(String id) async => throw _unavailable;

  @override
  Future<void> importConfig(String path) async => throw _unavailable;

  @override
  Future<void> addTunnel(WireGuardConfig config) async => throw _unavailable;

  @override
  Future<void> forget(String id) async => throw _unavailable;

  @override
  Future<void> dispose() async {}
}
