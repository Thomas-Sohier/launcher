// State of the automatic TDP controller.

import 'package:flutter/foundation.dart';

@immutable
sealed class AutoTdpState {
  const AutoTdpState();
}

/// Auto-TDP is not running.
final class AutoTdpIdle extends AutoTdpState {
  const AutoTdpIdle();

  @override
  bool operator ==(Object other) => other is AutoTdpIdle;

  @override
  int get hashCode => (AutoTdpIdle).hashCode;
}

/// Auto-TDP is actively adjusting the power limit for [gameId].
final class AutoTdpActive extends AutoTdpState {
  const AutoTdpActive({
    required this.gameId,
    required this.currentWatts,
    required this.targetFps,
    required this.minWatts,
    required this.maxWatts,
  });

  final String gameId;
  final int currentWatts;
  final int targetFps;
  final int minWatts;
  final int maxWatts;

  @override
  bool operator ==(Object other) =>
      other is AutoTdpActive &&
      other.gameId == gameId &&
      other.currentWatts == currentWatts &&
      other.targetFps == targetFps &&
      other.minWatts == minWatts &&
      other.maxWatts == maxWatts;

  @override
  int get hashCode =>
      Object.hash(gameId, currentWatts, targetFps, minWatts, maxWatts);
}

/// Auto-TDP is paused (e.g. overlay/menu open or game lost focus).
final class AutoTdpPaused extends AutoTdpState {
  const AutoTdpPaused({
    required this.gameId,
    required this.lastWatts,
    required this.targetFps,
  });

  final String gameId;
  final int lastWatts;
  final int targetFps;

  @override
  bool operator ==(Object other) =>
      other is AutoTdpPaused &&
      other.gameId == gameId &&
      other.lastWatts == lastWatts &&
      other.targetFps == targetFps;

  @override
  int get hashCode => Object.hash(gameId, lastWatts, targetFps);
}
