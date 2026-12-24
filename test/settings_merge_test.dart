// Guard for `Settings`: a field has to be copied into the constructor, fromMap,
// toMap, copyWith, merge, == and hashCode, and forgetting one is silent.
// A new field fails here until it gets its line in `_fields`.

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:toml/toml.dart';

/// Every field, with a value that differs from the default.
final _fields =
    <
      String,
      ({Settings Function(Settings) set, Object? Function(Settings) get})
    >{
      'background': (
        set: (s) => s.copyWith(background: 'bg.png'),
        get: (s) => s.background,
      ),
      'guideBinding': (
        set: (s) => s.copyWith(guideBinding: 'x'),
        get: (s) => s.guideBinding,
      ),
      'fallbackBindings': (
        set: (s) => s.copyWith(fallbackBindings: ['y']),
        get: (s) => s.fallbackBindings,
      ),
      'accent': (
        set: (s) => s.copyWith(accent: const Color(0xFF123456)),
        get: (s) => s.accent,
      ),
      'cornerRadiusFraction': (
        set: (s) => s.copyWith(cornerRadiusFraction: .5),
        get: (s) => s.cornerRadiusFraction,
      ),
      'tileAspectRatio': (
        set: (s) => s.copyWith(tileAspectRatio: 1.5),
        get: (s) => s.tileAspectRatio,
      ),
      'launchTimeout': (
        set: (s) => s.copyWith(launchTimeout: const Duration(seconds: 90)),
        get: (s) => s.launchTimeout,
      ),
      'closeTimeout': (
        set: (s) => s.copyWith(closeTimeout: const Duration(seconds: 90)),
        get: (s) => s.closeTimeout,
      ),
      'launcherWorkspace': (
        set: (s) => s.copyWith(launcherWorkspace: 7),
        get: (s) => s.launcherWorkspace,
      ),
      'appWorkspace': (
        set: (s) => s.copyWith(appWorkspace: 8),
        get: (s) => s.appWorkspace,
      ),
      'launcherAppId': (
        set: (s) => s.copyWith(launcherAppId: 'id'),
        get: (s) => s.launcherAppId,
      ),
      'userName': (
        set: (s) => s.copyWith(userName: 'bob'),
        get: (s) => s.userName,
      ),
      'avatar': (set: (s) => s.copyWith(avatar: 'b.png'), get: (s) => s.avatar),
      'showClock': (
        set: (s) => s.copyWith(showClock: false),
        get: (s) => s.showClock,
      ),
      'showNetwork': (
        set: (s) => s.copyWith(showNetwork: false),
        get: (s) => s.showNetwork,
      ),
      'showBattery': (
        set: (s) => s.copyWith(showBattery: false),
        get: (s) => s.showBattery,
      ),
      'showDesktopButton': (
        set: (s) => s.copyWith(showDesktopButton: false),
        get: (s) => s.showDesktopButton,
      ),
      'clockFormat': (
        set: (s) => s.copyWith(clockFormat: ClockFormat.h12),
        get: (s) => s.clockFormat,
      ),
      'showDate': (
        set: (s) => s.copyWith(showDate: true),
        get: (s) => s.showDate,
      ),
      'showControllerBattery': (
        set: (s) => s.copyWith(showControllerBattery: false),
        get: (s) => s.showControllerBattery,
      ),
      'overscanSafeAreaFraction': (
        set: (s) => s.copyWith(overscanSafeAreaFraction: .1),
        get: (s) => s.overscanSafeAreaFraction,
      ),
      'screenOffMinutes': (
        set: (s) => s.copyWith(screenOffMinutes: 15),
        get: (s) => s.screenOffMinutes,
      ),
      'autoSleepMinutes': (
        set: (s) => s.copyWith(autoSleepMinutes: 15),
        get: (s) => s.autoSleepMinutes,
      ),
      'ledMode': (
        set: (s) => s.copyWith(ledMode: LedMode.white),
        get: (s) => s.ledMode,
      ),
      'rumbleIntensity': (
        set: (s) => s.copyWith(rumbleIntensity: RumbleIntensity.low),
        get: (s) => s.rumbleIntensity,
      ),
      'lowBatteryWarningPercent': (
        set: (s) => s.copyWith(lowBatteryWarningPercent: 20),
        get: (s) => s.lowBatteryWarningPercent,
      ),
      'lowControllerBatteryWarningPercent': (
        set: (s) => s.copyWith(lowControllerBatteryWarningPercent: 10),
        get: (s) => s.lowControllerBatteryWarningPercent,
      ),
      'batteryEcoEnabled': (
        set: (s) => s.copyWith(batteryEcoEnabled: true),
        get: (s) => s.batteryEcoEnabled,
      ),
      'batteryEcoThresholdPercent': (
        set: (s) => s.copyWith(batteryEcoThresholdPercent: 20),
        get: (s) => s.batteryEcoThresholdPercent,
      ),
      'batteryEcoTdpWatts': (
        set: (s) => s.copyWith(batteryEcoTdpWatts: 8),
        get: (s) => s.batteryEcoTdpWatts,
      ),
      'batteryEcoFpsLimit': (
        set: (s) => s.copyWith(batteryEcoFpsLimit: 40),
        get: (s) => s.batteryEcoFpsLimit,
      ),
      'acBatteryProfileEnabled': (
        set: (s) => s.copyWith(acBatteryProfileEnabled: false),
        get: (s) => s.acBatteryProfileEnabled,
      ),
      'acTdpWatts': (
        set: (s) => s.copyWith(acTdpWatts: 28),
        get: (s) => s.acTdpWatts,
      ),
      'acRefreshRate': (
        set: (s) => s.copyWith(acRefreshRate: 60),
        get: (s) => s.acRefreshRate,
      ),
      'batteryTdpWatts': (
        set: (s) => s.copyWith(batteryTdpWatts: 12),
        get: (s) => s.batteryTdpWatts,
      ),
      'batteryRefreshRate': (
        set: (s) => s.copyWith(batteryRefreshRate: 144),
        get: (s) => s.batteryRefreshRate,
      ),
      'targetGamepad': (
        set: (s) => s.copyWith(targetGamepad: GamepadTarget.ds5),
        get: (s) => s.targetGamepad,
      ),
      'smartDockEnabled': (
        set: (s) => s.copyWith(smartDockEnabled: true),
        get: (s) => s.smartDockEnabled,
      ),
      'quickMenuComplete': (
        set: (s) => s.copyWith(quickMenuComplete: true),
        get: (s) => s.quickMenuComplete,
      ),
      'uiScale': (set: (s) => s.copyWith(uiScale: 1.25), get: (s) => s.uiScale),
      'folderSources': (
        set: (s) => s.copyWith(folderSources: {'steam'}),
        get: (s) => s.folderSources,
      ),
      'hiddenEntryIds': (
        set: (s) => s.copyWith(hiddenEntryIds: {'h'}),
        get: (s) => s.hiddenEntryIds,
      ),
      'favoriteEntries': (
        set: (s) => s.copyWith(favoriteEntries: ['f']),
        get: (s) => s.favoriteEntries,
      ),
      'gameFolders': (
        set: (s) => s.copyWith(gameFolders: ['/g']),
        get: (s) => s.gameFolders,
      ),
      'homeOrder': (
        set: (s) => s.copyWith(homeOrder: HomeOrder.config),
        get: (s) => s.homeOrder,
      ),
      'homeRowLimit': (
        set: (s) => s.copyWith(homeRowLimit: 20),
        get: (s) => s.homeRowLimit,
      ),
      'homeFilters': (
        set: (s) => s.copyWith(homeFilters: true),
        get: (s) => s.homeFilters,
      ),
      'gridColumns': (
        set: (s) => s.copyWith(gridColumns: 7),
        get: (s) => s.gridColumns,
      ),
      'exeRunner': (
        set: (s) => s.copyWith(exeRunner: 'runner'),
        get: (s) => s.exeRunner,
      ),
      'steamSource': (
        set: (s) => s.copyWith(steamSource: false),
        get: (s) => s.steamSource,
      ),
      'flatpakSource': (
        set: (s) => s.copyWith(flatpakSource: false),
        get: (s) => s.flatpakSource,
      ),
      'desktopSource': (
        set: (s) => s.copyWith(desktopSource: true),
        get: (s) => s.desktopSource,
      ),
      'emulationSource': (
        set: (s) => s.copyWith(emulationSource: false),
        get: (s) => s.emulationSource,
      ),
      'closeSteamAfterGame': (
        set: (s) => s.copyWith(closeSteamAfterGame: false),
        get: (s) => s.closeSteamAfterGame,
      ),
      'enhancements': (
        set: (s) => s.copyWith(enhancements: {'fsr4': 'on'}),
        get: (s) => s.enhancements,
      ),
      'quickPins': (
        set: (s) => s.copyWith(quickPins: const []),
        get: (s) => s.quickPins,
      ),
      'language': (
        set: (s) => s.copyWith(language: 'fr'),
        get: (s) => s.language,
      ),
      'animations': (
        set: (s) => s.copyWith(animations: false),
        get: (s) => s.animations,
      ),
      'soundEffects': (
        set: (s) => s.copyWith(soundEffects: false),
        get: (s) => s.soundEffects,
      ),
      'soundVolume': (
        set: (s) => s.copyWith(soundVolume: .3),
        get: (s) => s.soundVolume,
      ),
      'soundDevice': (
        set: (s) => s.copyWith(soundDevice: 'dev'),
        get: (s) => s.soundDevice,
      ),
    };

/// The `final` fields declared by `class Settings`, private `_` dropped.
Set<String> _declaredFields() {
  final source = File('lib/src/config/config_model.dart').readAsStringSync();
  final body = RegExp(
    r'^class Settings \{.*?^\}',
    multiLine: true,
    dotAll: true,
  ).firstMatch(source)!.group(0)!;
  return {
    for (final match in RegExp(
      r'^  (?:late )?final\s([^;=]+)[;=]',
      multiLine: true,
    ).allMatches(body))
      match.group(1)!.trim().split(RegExp(r'\s+')).last.replaceFirst('_', ''),
  };
}

/// What the configuration file keeps: written and read as `ConfigLoader` does.
Settings _reload(Settings settings) => LauncherConfig.fromMap(
  TomlDocument.parse(
    TomlDocument.fromMap(
      LauncherConfig(settings: settings, sections: const []).toMap(),
    ).toString(),
  ).toMap(),
).settings;

void main() {
  const base = Settings();
  final next = _fields.values.fold(base, (s, field) => field.set(s));

  test('every field of Settings is covered here', () {
    expect(
      _fields.keys.toSet(),
      _declaredFields(),
      reason:
          'Fields of Settings and `_fields` differ. For a new field: add it to '
          '`_fields` in test/settings_merge_test.dart (a non-default value), '
          'and to the constructor, fromMap, toMap, copyWith, merge, == and '
          'hashCode in lib/src/config/config_model.dart.',
    );
  });

  for (final MapEntry(key: name, value: field) in _fields.entries) {
    test('$name is not forgotten', () {
      final changed = field.set(base);
      final value = field.get(changed);
      void check(Object? actual, Object? expected, String where) =>
          expect(actual, expected, reason: 'Settings.$name: check $where');

      check(value, isNot(equals(field.get(base))), 'copyWith (parameter)');
      check(field.get(changed.copyWith()), value, 'copyWith (keeps it)');
      check(changed == base, isFalse, 'operator ==');
      check(changed.hashCode == base.hashCode, isFalse, 'hashCode');
      check(field.get(_reload(changed)), value, 'toMap and fromMap');
      check(field.get(Settings.merge(base, base, changed)), value, 'merge');
      check(field.get(Settings.merge(base, changed, base)), value, 'merge');
    });
  }

  test('all fields together survive the file and the merge', () {
    expect(_reload(next), next);
    expect(Settings.merge(base, base, next), next);
  });

  test('untouched fields keep the concurrent (current) value', () {
    final current = base.copyWith(userName: 'disk', uiScale: 1.5);
    final merged = Settings.merge(base, current, base.copyWith(language: 'fr'));
    expect(merged, current.copyWith(language: 'fr'));
  });

  test('dropping the avatar clears it', () {
    final merged = Settings.merge(next, next, next.copyWith(clearAvatar: true));
    expect(merged.avatar, isNull);
  });

  test('wave 2 settings default, clamp and snap hand-written values', () {
    final defaults = Settings.fromMap(const {});
    expect(defaults.homeFilters, isFalse);
    expect(defaults.lowBatteryWarningPercent, 15);
    expect(defaults.lowControllerBatteryWarningPercent, 25);
    expect(defaults.batteryEcoEnabled, isFalse);
    expect(defaults.batteryEcoThresholdPercent, 15);
    expect(defaults.batteryEcoTdpWatts, 10);
    expect(defaults.batteryEcoFpsLimit, 30);

    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 0,
      }).lowBatteryWarningPercent,
      0,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 12,
      }).lowBatteryWarningPercent,
      10,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 18,
      }).lowBatteryWarningPercent,
      20,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 99,
      }).lowBatteryWarningPercent,
      25,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 1,
      }).lowBatteryWarningPercent,
      5,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': -5,
      }).lowBatteryWarningPercent,
      15,
    );
    expect(
      Settings.fromMap(const {
        'low_controller_battery_warning_percent': 0,
      }).lowControllerBatteryWarningPercent,
      0,
    );
    expect(
      Settings.fromMap(const {
        'low_controller_battery_warning_percent': 12,
      }).lowControllerBatteryWarningPercent,
      10,
    );
    expect(
      Settings.fromMap(const {
        'low_controller_battery_warning_percent': -5,
      }).lowControllerBatteryWarningPercent,
      25,
    );

    expect(
      Settings.fromMap(const {
        'battery_eco_threshold_percent': 2,
      }).batteryEcoThresholdPercent,
      5,
    );
    expect(
      Settings.fromMap(const {
        'battery_eco_threshold_percent': 17,
      }).batteryEcoThresholdPercent,
      15,
    );
    expect(
      Settings.fromMap(const {
        'battery_eco_threshold_percent': 18,
      }).batteryEcoThresholdPercent,
      20,
    );
    expect(
      Settings.fromMap(const {
        'battery_eco_threshold_percent': 50,
      }).batteryEcoThresholdPercent,
      30,
    );

    expect(
      Settings.fromMap(const {'battery_eco_tdp_watts': 2}).batteryEcoTdpWatts,
      5,
    );
    expect(
      Settings.fromMap(const {'battery_eco_tdp_watts': 25}).batteryEcoTdpWatts,
      15,
    );

    expect(
      Settings.fromMap(const {'battery_eco_fps_limit': 34}).batteryEcoFpsLimit,
      30,
    );
    expect(
      Settings.fromMap(const {'battery_eco_fps_limit': 36}).batteryEcoFpsLimit,
      40,
    );
    expect(
      Settings.fromMap(const {'battery_eco_fps_limit': 43}).batteryEcoFpsLimit,
      45,
    );
    expect(
      Settings.fromMap(const {'battery_eco_fps_limit': 120}).batteryEcoFpsLimit,
      60,
    );
  });
}
