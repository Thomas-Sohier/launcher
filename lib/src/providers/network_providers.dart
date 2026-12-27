// Network indicator of the status bar, Wi-Fi networks and WireGuard tunnels,
// Riverpod-wrapped.
//
// This is the *only* place that knows which network backends exist. The status
// bar depends on [NetworkStatus] alone. Adding a target: `<os>_network.dart`
// implementing `NetworkPort`, one branch below, its test on a fake tree.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/network/application/http_phone_import.dart';
import 'package:switch_launcher/src/features/network/application/linux_network.dart';
import 'package:switch_launcher/src/features/network/application/linux_wifi.dart';
import 'package:switch_launcher/src/features/network/application/linux_wifi_recovery.dart';
import 'package:switch_launcher/src/features/network/application/linux_wireguard.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/network_manager.dart';
import 'package:switch_launcher/src/features/network/application/network_port.dart';
import 'package:switch_launcher/src/features/network/application/phone_import_port.dart';
import 'package:switch_launcher/src/features/network/application/wifi_port.dart';
import 'package:switch_launcher/src/features/network/application/wifi_recovery.dart';
import 'package:switch_launcher/src/features/network/application/wifi_recovery_port.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_port.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/providers/stream_notifier.dart';
import 'package:switch_launcher/src/shared/async/latest_wins.dart';

NetworkPort platformNetwork() {
  if (Platform.isLinux) return LinuxNetwork();
  return const UnsupportedNetwork();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it
/// so widget tests never read the developer's network.
NetworkPort Function() createNetworkPort = platformNetwork;

final networkPortProvider = Provider<NetworkPort>((_) => createNetworkPort());

final networkStatusProvider =
    NotifierProvider.autoDispose<NetworkStatusNotifier, NetworkStatus>(
      NetworkStatusNotifier.new,
    );

/// Follows [NetworkPort] while the status bar listens; how changes are
/// detected is the backend's business.
class NetworkStatusNotifier extends StreamFollowingNotifier<NetworkStatus> {
  @override
  Stream<NetworkStatus> Function() get source =>
      ref.watch(networkPortProvider).watch;

  @override
  NetworkStatus get initial => const NetworkUnknown();
}

WifiPort platformWifi() {
  if (Platform.isLinux) return LinuxWifi(DBusNetworkManagerSource());
  return const UnsupportedWifi();
}

/// Factory of the default backend, swapped by `test/flutter_test_config.dart`.
WifiPort Function() createWifiPort = platformWifi;

final wifiPortProvider = Provider<WifiPort>((ref) {
  final port = createWifiPort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

/// The networks in range, followed while something shows them.
final wifiStateProvider =
    NotifierProvider.autoDispose<WifiStateNotifier, WifiState>(
      WifiStateNotifier.new,
    );

class WifiStateNotifier extends StreamFollowingNotifier<WifiState> {
  @override
  Stream<WifiState> Function() get source => ref.watch(wifiPortProvider).watch;

  @override
  WifiState get initial => const WifiUnavailable();
}

/// What the page of a network shows, followed while it is open.
final wifiDetailsProvider = NotifierProvider.autoDispose
    .family<WifiDetailsNotifier, WifiDetails, String>(WifiDetailsNotifier.new);

class WifiDetailsNotifier extends StreamFollowingNotifier<WifiDetails> {
  WifiDetailsNotifier(this.ssid);

  final String ssid;

  @override
  Stream<WifiDetails> Function() get source {
    final port = ref.watch(wifiPortProvider);
    return () => port.watchDetails(ssid);
  }

  @override
  WifiDetails get initial => const WifiDetails();
}

WifiRecoveryPort platformWifiRecovery() {
  if (Platform.isLinux) return LinuxWifiRecovery(DBusNetworkManagerSource());
  return const UnsupportedWifiRecovery();
}

/// Factory of the default backend, swapped by `test/flutter_test_config.dart`.
WifiRecoveryPort Function() createWifiRecoveryPort = platformWifiRecovery;

final wifiRecoveryPortProvider = Provider<WifiRecoveryPort>((ref) {
  final port = createWifiRecoveryPort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

/// Watches the Wi-Fi link as long as the launcher runs, a game on screen
/// included: that is when a loss hurts.
final wifiRecoveryProvider = Provider<void>((ref) {
  final recovery = WifiRecovery(ref.watch(wifiRecoveryPortProvider));
  ref.onDispose(recovery.dispose);
});

WireGuardPort platformWireGuard() {
  if (Platform.isLinux) return LinuxWireGuard(DBusNetworkManagerSource());
  return const UnsupportedWireGuard();
}

/// Factory of the default backend, swapped by `test/flutter_test_config.dart`.
WireGuardPort Function() createWireGuardPort = platformWireGuard;

final wireGuardPortProvider = Provider<WireGuardPort>((ref) {
  final port = createWireGuardPort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

PhoneImportPort platformPhoneImport(NetworkPort network) {
  if (Platform.isLinux) {
    return HttpPhoneImport(
      localAddress: () async => switch (await network.watch().first) {
        NetworkWired(:final address) ||
        NetworkWireless(:final address) => address,
        NetworkOffline() || NetworkUnknown() => null,
      },
    );
  }
  return const UnsupportedPhoneImport();
}

/// Factory of the default backend, swapped by `test/flutter_test_config.dart`.
PhoneImportPort Function(NetworkPort network) createPhoneImportPort =
    platformPhoneImport;

final phoneImportPortProvider = Provider<PhoneImportPort>(
  (ref) => createPhoneImportPort(ref.watch(networkPortProvider)),
);

/// The tunnels as last seen: the quick menu opens on them, then
/// [wireGuardFollowerProvider] keeps them up to date.
final wireGuardProvider = NotifierProvider<WireGuardNotifier, WireGuardState>(
  WireGuardNotifier.new,
);

/// Keeps [wireGuardProvider] in step with the system while watched.
final wireGuardFollowerProvider = Provider.autoDispose<void>((ref) {
  final tunnels = ref.watch(wireGuardProvider.notifier);
  final subscription = ref
      .watch(wireGuardPortProvider)
      .watch()
      .listen(tunnels.observed);
  ref.onDispose(subscription.cancel);
});

class WireGuardNotifier extends Notifier<WireGuardState> {
  @override
  WireGuardState build() => const WireGuardUnavailable();

  /// A state announced by the system.
  void observed(WireGuardState next) => state = next;

  late final _switches = LatestWins<String?>(_switchTo);

  /// The next choice among "off" and each tunnel, shown at once. Quick presses
  /// end on the last one, never on two tunnels. Throws [NetworkException].
  Future<void> step(int direction) {
    final tunnels = state.tunnels;
    if (tunnels.isEmpty) return Future.value();
    // 0 is "off".
    final current = tunnels.indexWhere((tunnel) => tunnel.isUp) + 1;
    final next = (current + direction) % (tunnels.length + 1);
    return select(next == 0 ? null : tunnels[next - 1].id);
  }

  /// Leaves the tunnel [id] alone up, or none, shown at once: the active one is
  /// cut before the next connects. Throws [NetworkException].
  Future<void> select(String? id) {
    state = WireGuardReady([
      for (final tunnel in state.tunnels)
        tunnel.withLink(
          tunnel.id == id
              ? ConnectionLink.connecting
              : ConnectionLink.disconnected,
        ),
    ]);
    return _switches(id);
  }

  /// Leaves the tunnel [id] alone up, or none, from what the system says.
  Future<void> _switchTo(String? id) async {
    final port = ref.read(wireGuardPortProvider);
    try {
      final tunnels = (await port.watch().first).tunnels;
      for (final tunnel in tunnels) {
        if (tunnel.isUp && tunnel.id != id) await port.disconnect(tunnel.id);
      }
      if (id != null) await port.connect(id);
    } finally {
      // A refusal announces nothing: drop what was shown in advance.
      final actual = await port.watch().first;
      if (ref.mounted) state = actual;
    }
  }
}
