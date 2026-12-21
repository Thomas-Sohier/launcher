// Network indicator of the status bar, Riverpod-wrapped.
//
// This is the *only* place that knows which network backends exist. The status
// bar depends on [NetworkStatus] alone. Adding a target: `<os>_network.dart`
// implementing `NetworkPort`, one branch below, its test on a fake tree.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/network/application/linux_network.dart';
import 'package:switch_launcher/src/features/network/application/network_port.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/providers/stream_notifier.dart';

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
