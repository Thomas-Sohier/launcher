// Contract of the status bar's network indicator.
//
// The status bar only knows [NetworkStatus]; how a platform tells a cable from
// Wi-Fi lives in one file per platform next to this one, selected in
// `providers/network_providers.dart` (AGENTS.md §Portabilité).

import 'package:switch_launcher/src/features/network/models/network_status.dart';

abstract interface class NetworkPort {
  /// Current connection. Never throws: an unreadable state is reported as
  /// [NetworkUnknown].
  Future<NetworkStatus> status();
}

/// Platforms without a backend yet: the icon is hidden, nothing else changes.
class UnsupportedNetwork implements NetworkPort {
  const UnsupportedNetwork();

  @override
  Future<NetworkStatus> status() async => const NetworkUnknown();
}
