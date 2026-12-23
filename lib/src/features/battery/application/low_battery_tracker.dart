// Which battery readings deserve an alert. Pure state, no I/O.

import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';

/// The machine's second, last-chance threshold (the first one is
/// [BatteryStatus.low]).
const criticalBatteryPercent = 5;

enum BatteryAlertLevel { low, critical }

class LowBatteryTracker {
  BatteryAlertLevel? _machine;

  /// Alerts already given, by controller name: two pads of the same name
  /// count as two.
  final _controllers = <String, int>{};

  /// The threshold [status] has just crossed, once per threshold and per
  /// discharge; plugging in re-arms both. A [warningPercent] of `0` disables
  /// machine battery alerts.
  BatteryAlertLevel? machine(BatteryStatus? status, {int warningPercent = 15}) {
    if (status == null) return null;
    if (status.pluggedIn) {
      _machine = null;
      return null;
    }
    if (warningPercent <= 0) return null;
    final level = status.percent <= criticalBatteryPercent
        ? BatteryAlertLevel.critical
        : status.isLowAt(warningPercent)
        ? BatteryAlertLevel.low
        : null;
    if (level == null) return null;
    final given = _machine;
    if (given != null && given.index >= level.index) return null;
    return _machine = level;
  }

  /// The controllers that have just become low. One that disconnects stays
  /// alerted until it is seen charging or recharged. A [warningPercent] of `0`
  /// disables controller battery alerts.
  List<ControllerBattery> controllers(
    List<ControllerBattery> batteries, {
    int warningPercent = 25,
  }) {
    if (warningPercent <= 0) return const [];
    final low = <String, List<ControllerBattery>>{};
    for (final battery in batteries) {
      final list = low.putIfAbsent(battery.name, () => []);
      if (battery.isLowAt(warningPercent) && !battery.charging) {
        list.add(battery);
      }
    }
    final crossed = <ControllerBattery>[];
    for (final MapEntry(key: name, value: list) in low.entries) {
      if (list.isEmpty) {
        _controllers.remove(name);
        continue;
      }
      final given = _controllers[name] ?? 0;
      if (list.length > given) {
        crossed.addAll(list.skip(given));
        _controllers[name] = list.length;
      }
    }
    return crossed;
  }
}
