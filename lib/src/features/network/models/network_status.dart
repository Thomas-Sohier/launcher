// What the status bar shows about the network: the medium in use, whether it
// reaches beyond the machine, and the Wi-Fi signal when there is one.

import 'package:flutter/foundation.dart';

enum NetworkMedium { wired, wireless }

@immutable
sealed class NetworkStatus {
  const NetworkStatus();
}

/// The platform cannot tell (no backend yet): the status bar shows nothing
/// rather than a guess.
final class NetworkUnknown extends NetworkStatus {
  const NetworkUnknown();

  @override
  bool operator ==(Object other) => other is NetworkUnknown;

  @override
  int get hashCode => (NetworkUnknown).hashCode;
}

/// No route out of the machine. [medium] is the one it would use, so the icon
/// stays a struck Wi-Fi on a Wi-Fi box and a dimmed cable on a wired one.
final class NetworkOffline extends NetworkStatus {
  const NetworkOffline({this.medium});

  final NetworkMedium? medium;

  @override
  bool operator ==(Object other) =>
      other is NetworkOffline && other.medium == medium;

  @override
  int get hashCode => Object.hash(NetworkOffline, medium);
}

final class NetworkWired extends NetworkStatus {
  const NetworkWired();

  @override
  bool operator ==(Object other) => other is NetworkWired;

  @override
  int get hashCode => (NetworkWired).hashCode;
}

final class NetworkWireless extends NetworkStatus {
  const NetworkWireless({this.signal});

  /// Link quality from 0 to 1, null when the driver does not report it.
  final double? signal;

  /// Arcs of the status bar icon, from 1 to 3 (3 when unknown).
  int get bars => switch (signal) {
    null => 3,
    final s when s >= .6 => 3,
    final s when s >= .3 => 2,
    _ => 1,
  };

  @override
  bool operator ==(Object other) =>
      other is NetworkWireless && other.signal == signal;

  @override
  int get hashCode => Object.hash(NetworkWireless, signal);
}
