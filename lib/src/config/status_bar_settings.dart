import 'package:switch_launcher/src/config/config_value.dart';

/// Status bar clock: `clock_format = "24h" | "12h"`.
enum ClockFormat { h24, h12 }

/// What the status bar shows (Settings › Home › Status bar).
class StatusBarSettings extends ConfigValue {
  const StatusBarSettings({
    this.showClock = true,
    this.clockFormat = ClockFormat.h24,
    this.showDate = false,
    this.showNetwork = true,
    this.showBattery = true,
    this.showControllerBattery = true,
  });

  final bool showClock;

  /// 24-hour or 12-hour clock.
  final ClockFormat clockFormat;

  /// Short date ("jeu. 22 oct.") next to the profile picture, on the left.
  final bool showDate;
  final bool showNetwork;

  /// The machine's own battery (hidden anyway when there is none).
  final bool showBattery;

  /// Battery of the wireless controllers, left of the clock.
  final bool showControllerBattery;

  factory StatusBarSettings.fromMap(Map<String, dynamic> m) =>
      StatusBarSettings(
        showClock: (m['show_clock'] as bool?) ?? true,
        clockFormat: m['clock_format'] == '12h'
            ? ClockFormat.h12
            : ClockFormat.h24,
        showDate: (m['show_date'] as bool?) ?? false,
        showNetwork: (m['show_network'] as bool?) ?? true,
        showBattery: (m['show_battery'] as bool?) ?? true,
        showControllerBattery: (m['show_controller_battery'] as bool?) ?? true,
      );

  StatusBarSettings copyWith({
    bool? showClock,
    ClockFormat? clockFormat,
    bool? showDate,
    bool? showNetwork,
    bool? showBattery,
    bool? showControllerBattery,
  }) => StatusBarSettings(
    showClock: showClock ?? this.showClock,
    clockFormat: clockFormat ?? this.clockFormat,
    showDate: showDate ?? this.showDate,
    showNetwork: showNetwork ?? this.showNetwork,
    showBattery: showBattery ?? this.showBattery,
    showControllerBattery: showControllerBattery ?? this.showControllerBattery,
  );

  @override
  List<Object?> get values => [
    showClock,
    clockFormat,
    showDate,
    showNetwork,
    showBattery,
    showControllerBattery,
  ];
}
