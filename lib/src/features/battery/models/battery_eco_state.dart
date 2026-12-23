// Runtime state of the automatic Battery Eco Max mode.

import 'package:flutter/foundation.dart';

@immutable
sealed class BatteryEcoState {
  const BatteryEcoState();
}

/// Eco mode is not capping performance (battery OK, plugged in, or disabled).
final class BatteryEcoInactive extends BatteryEcoState {
  const BatteryEcoInactive();

  @override
  bool operator ==(Object other) => other is BatteryEcoInactive;

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() => 'BatteryEcoInactive()';
}

/// Eco mode is actively capping power and frame rate.
final class BatteryEcoActive extends BatteryEcoState {
  const BatteryEcoActive({
    required this.tdpWatts,
    required this.fpsLimit,
    required this.refreshRate,
  });

  final int tdpWatts;
  final int fpsLimit;
  final int refreshRate;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BatteryEcoActive &&
          other.tdpWatts == tdpWatts &&
          other.fpsLimit == fpsLimit &&
          other.refreshRate == refreshRate;

  @override
  int get hashCode => Object.hash(tdpWatts, fpsLimit, refreshRate);

  @override
  String toString() =>
      'BatteryEcoActive($tdpWatts W, $fpsLimit FPS, $refreshRate Hz)';
}

/// User manually adjusted a capped setting; stay out of the way until plugged
/// in or battery recovers above the hysteresis threshold.
final class BatteryEcoOverriddenUntilCharge extends BatteryEcoState {
  const BatteryEcoOverriddenUntilCharge();

  @override
  bool operator ==(Object other) => other is BatteryEcoOverriddenUntilCharge;

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() => 'BatteryEcoOverriddenUntilCharge()';
}
