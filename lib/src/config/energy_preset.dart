// One choice for everything that decides how long the battery lasts.

import 'package:switch_launcher/src/config/energy_settings.dart';
import 'package:switch_launcher/src/config/settings.dart';
import 'package:switch_launcher/src/domain/led_mode.dart';

/// What a preset sets. Everything else (mains power, warnings, docking) is left
/// as the player has it: nothing there costs battery life.
typedef EnergyPresetValues = ({
  int batteryTdpWatts,
  int batteryRefreshRate,
  int ecoThresholdPercent,
  int ecoTdpWatts,
  int ecoFpsLimit,
  int ecoBrightnessPercent,
  int screenOffMinutes,
  int autoSleepMinutes,
  LedMode ledMode,
});

enum EnergyPreset {
  longest((
    batteryTdpWatts: 8,
    batteryRefreshRate: 60,
    ecoThresholdPercent: 30,
    ecoTdpWatts: 6,
    ecoFpsLimit: 30,
    ecoBrightnessPercent: 40,
    screenOffMinutes: 2,
    autoSleepMinutes: 15,
    ledMode: LedMode.off,
  )),

  /// The default settings.
  balanced((
    batteryTdpWatts: PowerProfileSettings.defaultBatteryTdpWatts,
    batteryRefreshRate: PowerProfileSettings.defaultBatteryRefreshRate,
    ecoThresholdPercent: BatteryEcoSettings.defaultThresholdPercent,
    ecoTdpWatts: BatteryEcoSettings.defaultTdpWatts,
    ecoFpsLimit: BatteryEcoSettings.defaultFpsLimit,
    ecoBrightnessPercent: BatteryEcoSettings.defaultBrightnessPercent,
    screenOffMinutes: EnergySettings.defaultScreenOffMinutes,
    autoSleepMinutes: EnergySettings.defaultAutoSleepMinutes,
    ledMode: LedMode.off,
  )),
  performance((
    batteryTdpWatts: 20,
    batteryRefreshRate: 144,
    ecoThresholdPercent: 15,
    ecoTdpWatts: 10,
    ecoFpsLimit: 30,
    ecoBrightnessPercent: BatteryEcoSettings.maxBrightnessPercent,
    screenOffMinutes: 5,
    autoSleepMinutes: 30,
    ledMode: LedMode.accent,
  ));

  const EnergyPreset(this.settings);

  final EnergyPresetValues settings;

  Settings apply(Settings s) => s.copyWith(
    powerProfile: s.powerProfile.copyWith(
      enabled: true,
      batteryTdpWatts: settings.batteryTdpWatts,
      batteryRefreshRate: settings.batteryRefreshRate,
    ),
    eco: s.eco.copyWith(
      enabled: true,
      thresholdPercent: settings.ecoThresholdPercent,
      tdpWatts: settings.ecoTdpWatts,
      fpsLimit: settings.ecoFpsLimit,
      brightnessPercent: settings.ecoBrightnessPercent,
    ),
    energy: s.energy.copyWith(
      screenOffMinutes: settings.screenOffMinutes,
      autoSleepMinutes: settings.autoSleepMinutes,
    ),
    ledMode: settings.ledMode,
  );

  /// Whether [s] is what this preset sets, to the last value.
  bool matches(Settings s) => apply(s) == s;
}
