import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/config/config_model.dart';

/// What the status bar (and the battery reminders) read from [Settings].
@immutable
class StatusBarPrefs {
  const StatusBarPrefs({
    this.userName = 'Kiosk',
    this.avatar,
    this.showClock = true,
    this.clockFormat = ClockFormat.h24,
    this.showDate = false,
    this.showNetwork = true,
    this.showBattery = true,
    this.showControllerBattery = true,
  });

  factory StatusBarPrefs.fromSettings(Settings s) => StatusBarPrefs(
    userName: s.user.name,
    avatar: s.user.avatar,
    showClock: s.statusBar.showClock,
    clockFormat: s.statusBar.clockFormat,
    showDate: s.statusBar.showDate,
    showNetwork: s.statusBar.showNetwork,
    showBattery: s.statusBar.showBattery,
    showControllerBattery: s.statusBar.showControllerBattery,
  );

  final String userName;
  final String? avatar;
  final bool showClock;
  final ClockFormat clockFormat;
  final bool showDate;
  final bool showNetwork;
  final bool showBattery;
  final bool showControllerBattery;

  @override
  bool operator ==(Object other) =>
      other is StatusBarPrefs &&
      other.userName == userName &&
      other.avatar == avatar &&
      other.showClock == showClock &&
      other.clockFormat == clockFormat &&
      other.showDate == showDate &&
      other.showNetwork == showNetwork &&
      other.showBattery == showBattery &&
      other.showControllerBattery == showControllerBattery;

  @override
  int get hashCode => Object.hash(
    userName,
    avatar,
    showClock,
    clockFormat,
    showDate,
    showNetwork,
    showBattery,
    showControllerBattery,
  );
}
