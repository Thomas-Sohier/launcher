// The one choice for battery life: what it sets, what it leaves alone, and the
// figures its help gives.

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/models/energy_help.dart';

void main() {
  test('a new installation is on Balanced', () {
    expect(EnergyPreset.balanced.matches(const Settings()), isTrue);
    expect(EnergyPreset.balanced.apply(const Settings()), const Settings());
  });

  test('a preset only recognises itself, to the last value', () {
    for (final preset in EnergyPreset.values) {
      final settings = preset.apply(const Settings());
      expect(EnergyPreset.values.where((p) => p.matches(settings)), [preset]);
      expect(
        preset.matches(
          settings.copyWith(eco: settings.eco.copyWith(enabled: false)),
        ),
        isFalse,
      );
    }
  });

  test('mains power, warnings and the panel are the player’s', () {
    const mine = Settings(
      powerProfile: PowerProfileSettings(acTdpWatts: 18, acRefreshRate: 60),
      energy: EnergySettings(
        smartDock: true,
        lowBatteryWarningPercent: 20,
        panelSavingLevel: 3,
      ),
    );
    final settings = EnergyPreset.performance.apply(mine);
    expect(settings.powerProfile.acTdpWatts, 18);
    expect(settings.powerProfile.acRefreshRate, 60);
    expect(settings.energy.smartDock, isTrue);
    expect(settings.energy.lowBatteryWarningPercent, 20);
    expect(settings.energy.panelSavingLevel, 3);
  });

  test('every value is one its own row offers', () {
    for (final preset in EnergyPreset.values) {
      final settings = preset.apply(const Settings());
      expect(Settings.fromMap(settings.toMap()), settings, reason: preset.name);
    }
  });

  test('the help gives the real figures', () {
    final text = batteryLifeHelp.join(' ');
    for (final preset in EnergyPreset.values) {
      final values = preset.settings;
      expect(
        text,
        contains(
          '${values.batteryTdpWatts} W and ${values.batteryRefreshRate}',
        ),
      );
      if (preset == EnergyPreset.performance) continue;
      expect(
        text,
        contains('${values.ecoTdpWatts} W and ${values.ecoFpsLimit} FPS'),
      );
    }
  });
}
