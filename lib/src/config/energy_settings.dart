import 'package:switch_launcher/src/config/config_value.dart';

/// Screen and sleep delays, docking, low-battery warnings (Settings › Power &
/// screen).
class EnergySettings extends ConfigValue {
  const EnergySettings({
    this.screenOffMinutes = defaultScreenOffMinutes,
    this.autoSleepMinutes = defaultAutoSleepMinutes,
    this.smartDock = false,
    this.panelSavingLevel = 0,
    this.lowBatteryWarningPercent = defaultLowBatteryWarningPercent,
    this.lowControllerBatteryWarningPercent =
        defaultLowControllerBatteryWarningPercent,
  });

  /// Idle minutes on the home before the screen goes off (`screen_off_minutes`,
  /// 0 = never), one of [screenOffChoices]. Only where the launcher blanks the
  /// screen itself (dedicated gamescope session).
  final int screenOffMinutes;
  static const defaultScreenOffMinutes = 2;
  static const screenOffChoices = [0, 2, 5, 10, 15, 30];

  /// Minutes after screen-off before entering suspend (`s2idle`) while on
  /// battery (`auto_sleep_minutes`, 0 = never), one of [autoSleepChoices].
  final int autoSleepMinutes;
  static const defaultAutoSleepMinutes = 15;
  static const autoSleepChoices = [0, 15, 30];

  /// Smart dock mode (`smart_dock_enabled`): blanks internal screen and routes
  /// audio to HDMI/DP when an external display is connected.
  final bool smartDock;

  /// Backlight saving of the built-in panel while on battery
  /// (`panel_saving_level`, 0 = off, clamped to [maxPanelSavingLevel]): the
  /// panel dims its backlight and brightens the picture to make up for it, at
  /// the cost of some colour accuracy.
  final int panelSavingLevel;
  static const maxPanelSavingLevel = 4;

  /// Battery level triggering the low-battery warning
  /// (`low_battery_warning_percent`, 0 = off), one of
  /// [lowBatteryWarningChoices].
  final int lowBatteryWarningPercent;
  static const defaultLowBatteryWarningPercent = 15;
  static const lowBatteryWarningChoices = [0, 5, 10, 15, 20, 25];

  /// Controller battery level triggering the low-battery warning
  /// (`low_controller_battery_warning_percent`, 0 = off), one of
  /// [lowBatteryWarningChoices].
  final int lowControllerBatteryWarningPercent;
  static const defaultLowControllerBatteryWarningPercent = 25;

  factory EnergySettings.fromMap(Map<String, dynamic> m) => EnergySettings(
    screenOffMinutes: _screenOffFrom(m['screen_off_minutes']),
    autoSleepMinutes: _autoSleepFrom(m['auto_sleep_minutes']),
    smartDock: (m['smart_dock_enabled'] as bool?) ?? false,
    panelSavingLevel: switch (m['panel_saving_level']) {
      final num level when level.isFinite => level.round().clamp(
        0,
        maxPanelSavingLevel,
      ),
      _ => 0,
    },
    lowBatteryWarningPercent: _lowBatteryWarningFrom(
      m['low_battery_warning_percent'],
      fallback: defaultLowBatteryWarningPercent,
    ),
    lowControllerBatteryWarningPercent: _lowBatteryWarningFrom(
      m['low_controller_battery_warning_percent'],
      fallback: defaultLowControllerBatteryWarningPercent,
    ),
  );

  static int _screenOffFrom(Object? value) {
    if (value is! num || !value.isFinite || value < 0) {
      return defaultScreenOffMinutes;
    }
    if (value == 0) return 0;
    return nearestChoice(screenOffChoices.skip(1), value);
  }

  static int _autoSleepFrom(Object? value) {
    if (value is! num || !value.isFinite || value < 0) {
      return defaultAutoSleepMinutes;
    }
    if (value == 0) return 0;
    return nearestChoice(autoSleepChoices.skip(1), value);
  }

  static int _lowBatteryWarningFrom(Object? value, {required int fallback}) {
    if (value is! num || !value.isFinite || value < 0) return fallback;
    if (value == 0) return 0;
    return nearestChoice(lowBatteryWarningChoices.skip(1), value);
  }

  EnergySettings copyWith({
    int? screenOffMinutes,
    int? autoSleepMinutes,
    bool? smartDock,
    int? panelSavingLevel,
    int? lowBatteryWarningPercent,
    int? lowControllerBatteryWarningPercent,
  }) => EnergySettings(
    screenOffMinutes: screenOffMinutes ?? this.screenOffMinutes,
    autoSleepMinutes: autoSleepMinutes ?? this.autoSleepMinutes,
    smartDock: smartDock ?? this.smartDock,
    panelSavingLevel: panelSavingLevel ?? this.panelSavingLevel,
    lowBatteryWarningPercent:
        lowBatteryWarningPercent ?? this.lowBatteryWarningPercent,
    lowControllerBatteryWarningPercent:
        lowControllerBatteryWarningPercent ??
        this.lowControllerBatteryWarningPercent,
  );

  @override
  List<Object?> get values => [
    screenOffMinutes,
    autoSleepMinutes,
    smartDock,
    panelSavingLevel,
    lowBatteryWarningPercent,
    lowControllerBatteryWarningPercent,
  ];
}

/// Automatic Battery Eco Max mode when the battery gets low.
class BatteryEcoSettings extends ConfigValue {
  const BatteryEcoSettings({
    this.enabled = true,
    this.thresholdPercent = defaultThresholdPercent,
    this.tdpWatts = defaultTdpWatts,
    this.fpsLimit = defaultFpsLimit,
    this.brightnessPercent = defaultBrightnessPercent,
  });

  /// `battery_eco_enabled`.
  final bool enabled;

  /// Battery percentage activating automatic eco mode
  /// (`battery_eco_threshold_percent`), clamped to 5..30 % in steps of 5.
  final int thresholdPercent;
  static const defaultThresholdPercent = 30;
  static const minThresholdPercent = 5;
  static const maxThresholdPercent = 30;

  /// Transient TDP ceiling (W) in automatic eco mode
  /// (`battery_eco_tdp_watts`), clamped to 5..15 W.
  final int tdpWatts;
  static const defaultTdpWatts = 8;
  static const minTdpWatts = 5;
  static const maxTdpWatts = 15;

  /// Transient FPS ceiling in automatic eco mode (`battery_eco_fps_limit`),
  /// one of [fpsChoices].
  final int fpsLimit;
  static const defaultFpsLimit = 30;
  static const fpsChoices = [30, 40, 45, 60];

  /// Brightness ceiling (%) in automatic eco mode
  /// (`battery_eco_brightness_percent`), clamped to 20..100 % in steps of 5;
  /// [maxBrightnessPercent] leaves the brightness alone.
  final int brightnessPercent;
  static const defaultBrightnessPercent = 50;
  static const minBrightnessPercent = 20;
  static const maxBrightnessPercent = 100;

  factory BatteryEcoSettings.fromMap(Map<String, dynamic> m) =>
      BatteryEcoSettings(
        enabled: (m['battery_eco_enabled'] as bool?) ?? true,
        thresholdPercent: _stepFrom(
          m['battery_eco_threshold_percent'],
          defaultThresholdPercent,
          minThresholdPercent,
          maxThresholdPercent,
        ),
        tdpWatts: switch (m['battery_eco_tdp_watts']) {
          final num w when w.isFinite => w.round().clamp(
            minTdpWatts,
            maxTdpWatts,
          ),
          _ => defaultTdpWatts,
        },
        fpsLimit: _fpsFrom(m['battery_eco_fps_limit']),
        brightnessPercent: _stepFrom(
          m['battery_eco_brightness_percent'],
          defaultBrightnessPercent,
          minBrightnessPercent,
          maxBrightnessPercent,
        ),
      );

  /// [value] to the nearest step of 5, between [min] and [max].
  static int _stepFrom(Object? value, int fallback, int min, int max) {
    if (value is! num || !value.isFinite) return fallback;
    return ((value.clamp(min, max) / 5).round() * 5).clamp(min, max);
  }

  static int _fpsFrom(Object? value) {
    if (value is! num || !value.isFinite || value <= 0) return defaultFpsLimit;
    return nearestChoice(fpsChoices, value);
  }

  BatteryEcoSettings copyWith({
    bool? enabled,
    int? thresholdPercent,
    int? tdpWatts,
    int? fpsLimit,
    int? brightnessPercent,
  }) => BatteryEcoSettings(
    enabled: enabled ?? this.enabled,
    thresholdPercent: thresholdPercent ?? this.thresholdPercent,
    tdpWatts: tdpWatts ?? this.tdpWatts,
    fpsLimit: fpsLimit ?? this.fpsLimit,
    brightnessPercent: brightnessPercent ?? this.brightnessPercent,
  );

  @override
  List<Object?> get values => [
    enabled,
    thresholdPercent,
    tdpWatts,
    fpsLimit,
    brightnessPercent,
  ];
}

/// Automatic AC vs battery performance profile switching.
class PowerProfileSettings extends ConfigValue {
  const PowerProfileSettings({
    this.enabled = true,
    this.acTdpWatts = defaultAcTdpWatts,
    this.acRefreshRate = defaultAcRefreshRate,
    this.batteryTdpWatts = defaultBatteryTdpWatts,
    this.batteryRefreshRate = defaultBatteryRefreshRate,
  });

  /// `ac_battery_profile_enabled`.
  final bool enabled;

  static const minTdpWatts = 5;
  static const maxTdpWatts = 30;
  static const refreshChoices = [60, 144];

  /// Transient TDP target (W) on AC power (`ac_tdp_watts`), clamped to 5..30 W.
  final int acTdpWatts;
  static const defaultAcTdpWatts = 25;

  /// Transient refresh rate (Hz) on AC power (`ac_refresh_rate`).
  final int acRefreshRate;
  static const defaultAcRefreshRate = 144;

  /// Transient TDP ceiling (W) on battery (`battery_tdp_watts`), clamped to
  /// 5..30 W.
  final int batteryTdpWatts;
  static const defaultBatteryTdpWatts = 10;

  /// Transient refresh rate ceiling (Hz) on battery (`battery_refresh_rate`).
  final int batteryRefreshRate;
  static const defaultBatteryRefreshRate = 60;

  factory PowerProfileSettings.fromMap(Map<String, dynamic> m) =>
      PowerProfileSettings(
        enabled: (m['ac_battery_profile_enabled'] as bool?) ?? true,
        acTdpWatts: _tdpFrom(m['ac_tdp_watts'], defaultAcTdpWatts),
        acRefreshRate: _refreshFrom(m['ac_refresh_rate'], defaultAcRefreshRate),
        batteryTdpWatts: _tdpFrom(
          m['battery_tdp_watts'],
          defaultBatteryTdpWatts,
        ),
        batteryRefreshRate: _refreshFrom(
          m['battery_refresh_rate'],
          defaultBatteryRefreshRate,
        ),
      );

  static int _tdpFrom(Object? value, int fallback) =>
      value is num && value.isFinite
      ? value.round().clamp(minTdpWatts, maxTdpWatts)
      : fallback;

  static int _refreshFrom(Object? value, int fallback) {
    if (value is! num || !value.isFinite || value <= 0) return fallback;
    return nearestChoice(refreshChoices, value);
  }

  PowerProfileSettings copyWith({
    bool? enabled,
    int? acTdpWatts,
    int? acRefreshRate,
    int? batteryTdpWatts,
    int? batteryRefreshRate,
  }) => PowerProfileSettings(
    enabled: enabled ?? this.enabled,
    acTdpWatts: acTdpWatts ?? this.acTdpWatts,
    acRefreshRate: acRefreshRate ?? this.acRefreshRate,
    batteryTdpWatts: batteryTdpWatts ?? this.batteryTdpWatts,
    batteryRefreshRate: batteryRefreshRate ?? this.batteryRefreshRate,
  );

  @override
  List<Object?> get values => [
    enabled,
    acTdpWatts,
    acRefreshRate,
    batteryTdpWatts,
    batteryRefreshRate,
  ];
}
