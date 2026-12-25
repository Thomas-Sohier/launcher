// The machine's own battery, as the status bar sees it.

import 'package:flutter/foundation.dart';

enum BatteryCharge { discharging, charging, full }

@immutable
class BatteryStatus {
  const BatteryStatus({
    required this.percent,
    this.charge = BatteryCharge.discharging,
    this.remaining,
    this.powerWatts,
    this.fullWattHours,
  });

  /// 0–100.
  final int percent;
  final BatteryCharge charge;

  /// Time to empty (discharging) or to full (charging), when known.
  final Duration? remaining;

  /// Charge or discharge rate in watts, when reported by the backend.
  final double? powerWatts;

  /// What the battery holds once full, in Wh, when reported by the backend.
  final double? fullWattHours;

  bool get charging => charge == BatteryCharge.charging;

  /// On mains power: charging or already full.
  bool get pluggedIn => charge != BatteryCharge.discharging;

  bool get low => !pluggedIn && percent < 15;

  /// Whether the battery is at or below [threshold] while discharging.
  /// A threshold of `0` disables the warning.
  bool isLowAt(int threshold) =>
      !pluggedIn && threshold > 0 && percent <= threshold;

  @override
  bool operator ==(Object other) =>
      other is BatteryStatus &&
      other.percent == percent &&
      other.charge == charge &&
      other.remaining == remaining &&
      other.powerWatts == powerWatts &&
      other.fullWattHours == fullWattHours;

  @override
  int get hashCode =>
      Object.hash(percent, charge, remaining, powerWatts, fullWattHours);

  @override
  String toString() =>
      'BatteryStatus($percent %, $charge, $remaining, ${powerWatts}W)';
}
