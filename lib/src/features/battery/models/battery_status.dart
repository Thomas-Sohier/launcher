// The machine's own battery, as the status bar sees it.

import 'package:flutter/foundation.dart';

enum BatteryCharge { discharging, charging, full }

@immutable
class BatteryStatus {
  const BatteryStatus({
    required this.percent,
    this.charge = BatteryCharge.discharging,
    this.remaining,
  });

  /// 0–100.
  final int percent;
  final BatteryCharge charge;

  /// Time to empty (discharging) or to full (charging), when known.
  final Duration? remaining;

  bool get charging => charge == BatteryCharge.charging;

  /// On mains power: charging or already full.
  bool get pluggedIn => charge != BatteryCharge.discharging;

  bool get low => !pluggedIn && percent < 15;

  @override
  bool operator ==(Object other) =>
      other is BatteryStatus &&
      other.percent == percent &&
      other.charge == charge &&
      other.remaining == remaining;

  @override
  int get hashCode => Object.hash(percent, charge, remaining);

  @override
  String toString() => 'BatteryStatus($percent %, $charge, $remaining)';
}
