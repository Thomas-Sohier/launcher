// Network indicator of the status bar, Riverpod-wrapped.
//
// This is the *only* place that knows which network backends exist. The status
// bar depends on [NetworkStatus] alone. Adding a target: `<os>_network.dart`
// implementing `NetworkPort`, one branch below, its test on a fake tree.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/network/application/linux_network.dart';
import 'package:switch_launcher/src/features/network/application/network_port.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';

NetworkPort platformNetwork() {
  if (Platform.isLinux) return LinuxNetwork();
  return const UnsupportedNetwork();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it
/// so widget tests never read the developer's network.
NetworkPort Function() createNetworkPort = platformNetwork;

final networkPortProvider = Provider<NetworkPort>((_) => createNetworkPort());

/// How often the status bar asks again; a cable unplugged shows within it.
const networkPollInterval = Duration(seconds: 5);

final networkStatusProvider =
    NotifierProvider<NetworkStatusNotifier, NetworkStatus>(
      NetworkStatusNotifier.new,
    );

/// Polls [NetworkPort] while the status bar listens; the timer stops with it.
class NetworkStatusNotifier extends Notifier<NetworkStatus> {
  @override
  NetworkStatus build() {
    final port = ref.watch(networkPortProvider);
    // The fallback always answers the same: nothing to poll.
    if (port is UnsupportedNetwork) return const NetworkUnknown();
    final timer = Timer.periodic(networkPollInterval, (_) => _refresh(port));
    ref.onDispose(timer.cancel);
    _refresh(port);
    return const NetworkUnknown();
  }

  Future<void> _refresh(NetworkPort port) async {
    final next = await port.status();
    if (ref.mounted) state = next;
  }
}
