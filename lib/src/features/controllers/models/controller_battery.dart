// Battery of one wireless controller, as the status bar shows it.

import 'package:flutter/foundation.dart';

enum BatteryLevel { critical, low, normal, high, full, unknown }

/// Side of a detachable split controller half (e.g. left / right handle).
enum ControllerSide { left, right }

@immutable
class ControllerBattery {
  const ControllerBattery({
    required this.name,
    this.percent,
    BatteryLevel? level,
    this.charging = false,
    this.docked = false,
    this.isVirtual = false,
    this.inputNode,
    this.side,
  }) : _level = level;

  /// Controller name, e.g. "Xbox Wireless Controller".
  final String name;

  /// The input device this battery belongs to, when the platform can tell:
  /// on Linux the `event*` node name the power supply's HID device exports
  /// (`event20`), compared with the last segment of an input device path.
  /// Null leaves the battery unattached to a controller.
  final String? inputNode;

  /// Charge from 0 to 100, null when the driver only reports a level.
  final int? percent;
  final BatteryLevel? _level;
  final bool charging;

  /// Whether a detachable controller is attached to the console rails.
  final bool docked;

  /// Whether this battery belongs to an emulated virtual controller (e.g.
  /// InputPlumber's DualSense `uhid` node).
  final bool isVirtual;

  /// Non-null when this battery belongs to one half of a detachable split
  /// controller.
  final ControllerSide? side;

  /// Whether this battery belongs to a detachable split controller half.
  bool get isDetachable => side != null;

  /// Coarse level: given by the driver, else derived from [percent].
  BatteryLevel get level =>
      _level ??
      switch (percent) {
        null => BatteryLevel.unknown,
        final p when p <= 10 => BatteryLevel.critical,
        final p when p <= 25 => BatteryLevel.low,
        final p when p <= 60 => BatteryLevel.normal,
        final p when p < 95 => BatteryLevel.high,
        _ => BatteryLevel.full,
      };

  /// Fill of the battery glyph, from 0 to 1.
  double get fill => switch (percent) {
    final p? => p / 100,
    null => switch (level) {
      BatteryLevel.critical => .05,
      BatteryLevel.low => .25,
      BatteryLevel.normal => .55,
      BatteryLevel.high => .8,
      BatteryLevel.full => 1,
      BatteryLevel.unknown => .5,
    },
  };

  bool get isLow => level == BatteryLevel.critical || level == BatteryLevel.low;

  /// Whether this controller is at or below [threshold] percent.
  ///
  /// A [threshold] of `0` disables alerts. When the driver only reports a
  /// coarse [level], falls back to [isLow].
  bool isLowAt(int threshold) {
    if (threshold <= 0) return false;
    final p = percent;
    return p != null ? p <= threshold : isLow;
  }

  @override
  bool operator ==(Object other) =>
      other is ControllerBattery &&
      other.name == name &&
      other.percent == percent &&
      other.level == level &&
      other.charging == charging &&
      other.docked == docked &&
      other.isVirtual == isVirtual &&
      other.inputNode == inputNode &&
      other.side == side;

  @override
  int get hashCode => Object.hash(
    name,
    percent,
    level,
    charging,
    docked,
    isVirtual,
    inputNode,
    side,
  );
}
