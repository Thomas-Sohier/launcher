// Contract of the status bar's network indicator.
//
// The status bar only knows [NetworkStatus]; how a platform tells a cable from
// Wi-Fi, and whether it is notified of changes or polls, lives in one file per
// platform next to this one, selected in `providers/network_providers.dart`
// (AGENTS.md §Portabilité).

import 'package:switch_launcher/src/features/network/models/network_status.dart';

abstract interface class NetworkPort {
  /// The current connection when listened to, then each time it changes.
  /// Never fails: an unreadable state is reported as [NetworkUnknown].
  Stream<NetworkStatus> watch();
}

/// Platforms without a backend yet: the icon is hidden, nothing else changes.
class UnsupportedNetwork implements NetworkPort {
  const UnsupportedNetwork();

  @override
  Stream<NetworkStatus> watch() => Stream.value(const NetworkUnknown());
}
