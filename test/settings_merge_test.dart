// Guard for `Settings`: a field has to be copied into the constructor, fromMap,
// toMap, copyWith, merge, == and hashCode, and forgetting one is silent.
// A new field fails here until it gets its line in `_fields`.

import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/home_order.dart';
import 'package:switch_launcher/src/domain/led_mode.dart';
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:toml/toml.dart';

/// Every setting (`group.field` for those in a group), with a value that differs
/// from the default.
final _fields =
    <
      String,
      ({Settings Function(Settings) set, Object? Function(Settings) get})
    >{
      'updateChannel': (
        set: (s) => s.copyWith(updateChannel: UpdateChannel.beta),
        get: (s) => s.updateChannel,
      ),
      'trackPlayTime': (
        set: (s) => s.copyWith(trackPlayTime: false),
        get: (s) => s.trackPlayTime,
      ),
      'user.name': (
        set: (s) => s.copyWith(user: s.user.copyWith(name: 'bob')),
        get: (s) => s.user.name,
      ),
      'user.avatar': (
        set: (s) => s.copyWith(user: s.user.copyWith(avatar: 'b.png')),
        get: (s) => s.user.avatar,
      ),
      'home.background': (
        set: (s) => s.copyWith(home: s.home.copyWith(background: 'bg.png')),
        get: (s) => s.home.background,
      ),
      'home.cornerRadiusFraction': (
        set: (s) => s.copyWith(home: s.home.copyWith(cornerRadiusFraction: .5)),
        get: (s) => s.home.cornerRadiusFraction,
      ),
      'home.tileAspectRatio': (
        set: (s) => s.copyWith(home: s.home.copyWith(tileAspectRatio: 1.5)),
        get: (s) => s.home.tileAspectRatio,
      ),
      'home.showDesktopButton': (
        set: (s) => s.copyWith(home: s.home.copyWith(showDesktopButton: false)),
        get: (s) => s.home.showDesktopButton,
      ),
      'home.folderSources': (
        set: (s) => s.copyWith(home: s.home.copyWith(folderSources: {'steam'})),
        get: (s) => s.home.folderSources,
      ),
      'home.hiddenEntryIds': (
        set: (s) => s.copyWith(home: s.home.copyWith(hiddenEntryIds: {'h'})),
        get: (s) => s.home.hiddenEntryIds,
      ),
      'home.favoriteEntries': (
        set: (s) => s.copyWith(home: s.home.copyWith(favoriteEntries: ['f'])),
        get: (s) => s.home.favoriteEntries,
      ),
      'home.order': (
        set: (s) => s.copyWith(home: s.home.copyWith(order: HomeOrder.config)),
        get: (s) => s.home.order,
      ),
      'home.rowLimit': (
        set: (s) => s.copyWith(home: s.home.copyWith(rowLimit: 20)),
        get: (s) => s.home.rowLimit,
      ),
      'home.filters': (
        set: (s) => s.copyWith(home: s.home.copyWith(filters: true)),
        get: (s) => s.home.filters,
      ),
      'home.gridColumns': (
        set: (s) => s.copyWith(home: s.home.copyWith(gridColumns: 7)),
        get: (s) => s.home.gridColumns,
      ),
      'home.wallpaperDim': (
        set: (s) => s.copyWith(home: s.home.copyWith(wallpaperDim: .4)),
        get: (s) => s.home.wallpaperDim,
      ),
      'home.wallpaperBlur': (
        set: (s) => s.copyWith(home: s.home.copyWith(wallpaperBlur: 8)),
        get: (s) => s.home.wallpaperBlur,
      ),
      'statusBar.showClock': (
        set: (s) =>
            s.copyWith(statusBar: s.statusBar.copyWith(showClock: false)),
        get: (s) => s.statusBar.showClock,
      ),
      'statusBar.showNetwork': (
        set: (s) =>
            s.copyWith(statusBar: s.statusBar.copyWith(showNetwork: false)),
        get: (s) => s.statusBar.showNetwork,
      ),
      'statusBar.showBattery': (
        set: (s) =>
            s.copyWith(statusBar: s.statusBar.copyWith(showBattery: false)),
        get: (s) => s.statusBar.showBattery,
      ),
      'statusBar.clockFormat': (
        set: (s) => s.copyWith(
          statusBar: s.statusBar.copyWith(clockFormat: ClockFormat.h12),
        ),
        get: (s) => s.statusBar.clockFormat,
      ),
      'statusBar.showDate': (
        set: (s) => s.copyWith(statusBar: s.statusBar.copyWith(showDate: true)),
        get: (s) => s.statusBar.showDate,
      ),
      'statusBar.showControllerBattery': (
        set: (s) => s.copyWith(
          statusBar: s.statusBar.copyWith(showControllerBattery: false),
        ),
        get: (s) => s.statusBar.showControllerBattery,
      ),
      'sources.gameFolders': (
        set: (s) =>
            s.copyWith(sources: s.sources.copyWith(gameFolders: ['/g'])),
        get: (s) => s.sources.gameFolders,
      ),
      'sources.exeRunner': (
        set: (s) =>
            s.copyWith(sources: s.sources.copyWith(exeRunner: 'runner')),
        get: (s) => s.sources.exeRunner,
      ),
      'sources.steam': (
        set: (s) => s.copyWith(sources: s.sources.copyWith(steam: false)),
        get: (s) => s.sources.steam,
      ),
      'sources.flatpak': (
        set: (s) => s.copyWith(sources: s.sources.copyWith(flatpak: false)),
        get: (s) => s.sources.flatpak,
      ),
      'sources.desktop': (
        set: (s) => s.copyWith(sources: s.sources.copyWith(desktop: true)),
        get: (s) => s.sources.desktop,
      ),
      'sources.emulation': (
        set: (s) => s.copyWith(sources: s.sources.copyWith(emulation: false)),
        get: (s) => s.sources.emulation,
      ),
      'sources.closeSteamAfterGame': (
        set: (s) =>
            s.copyWith(sources: s.sources.copyWith(closeSteamAfterGame: false)),
        get: (s) => s.sources.closeSteamAfterGame,
      ),
      'sources.steamGridDbApiKey': (
        set: (s) =>
            s.copyWith(sources: s.sources.copyWith(steamGridDbApiKey: 'key')),
        get: (s) => s.sources.steamGridDbApiKey,
      ),
      'sources.customArtworks': (
        set: (s) => s.copyWith(
          sources: s.sources.copyWith(
            customArtworks: const {'steam:480490': '/covers/prey.img'},
          ),
        ),
        get: (s) => s.sources.customArtworks,
      ),
      'sound.effects': (
        set: (s) => s.copyWith(sound: s.sound.copyWith(effects: false)),
        get: (s) => s.sound.effects,
      ),
      'sound.volume': (
        set: (s) => s.copyWith(sound: s.sound.copyWith(volume: .3)),
        get: (s) => s.sound.volume,
      ),
      'sound.device': (
        set: (s) => s.copyWith(sound: s.sound.copyWith(device: 'dev')),
        get: (s) => s.sound.device,
      ),
      'energy.screenOffMinutes': (
        set: (s) => s.copyWith(energy: s.energy.copyWith(screenOffMinutes: 15)),
        get: (s) => s.energy.screenOffMinutes,
      ),
      'energy.autoSleepMinutes': (
        set: (s) => s.copyWith(energy: s.energy.copyWith(autoSleepMinutes: 30)),
        get: (s) => s.energy.autoSleepMinutes,
      ),
      'energy.smartDock': (
        set: (s) => s.copyWith(energy: s.energy.copyWith(smartDock: true)),
        get: (s) => s.energy.smartDock,
      ),
      'energy.lowBatteryWarningPercent': (
        set: (s) =>
            s.copyWith(energy: s.energy.copyWith(lowBatteryWarningPercent: 20)),
        get: (s) => s.energy.lowBatteryWarningPercent,
      ),
      'energy.lowControllerBatteryWarningPercent': (
        set: (s) => s.copyWith(
          energy: s.energy.copyWith(lowControllerBatteryWarningPercent: 10),
        ),
        get: (s) => s.energy.lowControllerBatteryWarningPercent,
      ),
      'energy.panelSavingLevel': (
        set: (s) => s.copyWith(energy: s.energy.copyWith(panelSavingLevel: 3)),
        get: (s) => s.energy.panelSavingLevel,
      ),
      'eco.enabled': (
        set: (s) => s.copyWith(eco: s.eco.copyWith(enabled: false)),
        get: (s) => s.eco.enabled,
      ),
      'eco.thresholdPercent': (
        set: (s) => s.copyWith(eco: s.eco.copyWith(thresholdPercent: 20)),
        get: (s) => s.eco.thresholdPercent,
      ),
      'eco.tdpWatts': (
        set: (s) => s.copyWith(eco: s.eco.copyWith(tdpWatts: 7)),
        get: (s) => s.eco.tdpWatts,
      ),
      'eco.fpsLimit': (
        set: (s) => s.copyWith(eco: s.eco.copyWith(fpsLimit: 40)),
        get: (s) => s.eco.fpsLimit,
      ),
      'eco.brightnessPercent': (
        set: (s) => s.copyWith(eco: s.eco.copyWith(brightnessPercent: 40)),
        get: (s) => s.eco.brightnessPercent,
      ),
      'powerProfile.enabled': (
        set: (s) =>
            s.copyWith(powerProfile: s.powerProfile.copyWith(enabled: false)),
        get: (s) => s.powerProfile.enabled,
      ),
      'powerProfile.acTdpWatts': (
        set: (s) =>
            s.copyWith(powerProfile: s.powerProfile.copyWith(acTdpWatts: 28)),
        get: (s) => s.powerProfile.acTdpWatts,
      ),
      'powerProfile.acRefreshRate': (
        set: (s) => s.copyWith(
          powerProfile: s.powerProfile.copyWith(acRefreshRate: 60),
        ),
        get: (s) => s.powerProfile.acRefreshRate,
      ),
      'powerProfile.batteryTdpWatts': (
        set: (s) => s.copyWith(
          powerProfile: s.powerProfile.copyWith(batteryTdpWatts: 12),
        ),
        get: (s) => s.powerProfile.batteryTdpWatts,
      ),
      'powerProfile.batteryRefreshRate': (
        set: (s) => s.copyWith(
          powerProfile: s.powerProfile.copyWith(batteryRefreshRate: 144),
        ),
        get: (s) => s.powerProfile.batteryRefreshRate,
      ),
      'session.launchTimeout': (
        set: (s) => s.copyWith(
          session: s.session.copyWith(
            launchTimeout: const Duration(seconds: 90),
          ),
        ),
        get: (s) => s.session.launchTimeout,
      ),
      'session.closeTimeout': (
        set: (s) => s.copyWith(
          session: s.session.copyWith(
            closeTimeout: const Duration(seconds: 90),
          ),
        ),
        get: (s) => s.session.closeTimeout,
      ),
      'session.launcherWorkspace': (
        set: (s) =>
            s.copyWith(session: s.session.copyWith(launcherWorkspace: 7)),
        get: (s) => s.session.launcherWorkspace,
      ),
      'session.appWorkspace': (
        set: (s) => s.copyWith(session: s.session.copyWith(appWorkspace: 8)),
        get: (s) => s.session.appWorkspace,
      ),
      'session.launcherAppId': (
        set: (s) =>
            s.copyWith(session: s.session.copyWith(launcherAppId: 'id')),
        get: (s) => s.session.launcherAppId,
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
      'uiScale': (set: (s) => s.copyWith(uiScale: 1.25), get: (s) => s.uiScale),
      'animations': (
        set: (s) => s.copyWith(animations: false),
        get: (s) => s.animations,
      ),
      'language': (
        set: (s) => s.copyWith(language: 'fr'),
        get: (s) => s.language,
      ),
      'quickPins': (
        set: (s) => s.copyWith(quickPins: const []),
        get: (s) => s.quickPins,
      ),
      'quickMenuComplete': (
        set: (s) => s.copyWith(quickMenuComplete: true),
        get: (s) => s.quickMenuComplete,
      ),
      'ledMode': (
        set: (s) => s.copyWith(ledMode: LedMode.white),
        get: (s) => s.ledMode,
      ),
      'rumbleIntensity': (
        set: (s) => s.copyWith(rumbleIntensity: RumbleIntensity.low),
        get: (s) => s.rumbleIntensity,
      ),
      'targetGamepad': (
        set: (s) => s.copyWith(targetGamepad: GamepadTarget.ds5),
        get: (s) => s.targetGamepad,
      ),
    };

/// The source of every class of the configuration model, by class name.
Map<String, String> _classes() => {
  for (final file in Directory('lib/src/config').listSync().whereType<File>())
    for (final match in RegExp(
      r'^class (\w+) extends ConfigValue \{.*?^\}',
      multiLine: true,
      dotAll: true,
    ).allMatches(file.readAsStringSync()))
      match.group(1)!: match.group(0)!,
};

/// The `final` fields declared by [type], private `_` dropped; a field holding a
/// group gives the fields of that group, as `group.field`.
Set<String> _declaredFields(Map<String, String> classes, String type) {
  final fields = <String>{};
  for (final match in RegExp(
    r'^  (?:late )?final\s([^;=]+)[;=]',
    multiLine: true,
  ).allMatches(classes[type]!)) {
    final words = match.group(1)!.trim().split(RegExp(r'\s+'));
    final name = words.last.replaceFirst('_', '');
    if (classes.containsKey(words.first)) {
      fields.addAll(
        _declaredFields(classes, words.first).map((field) => '$name.$field'),
      );
    } else {
      fields.add(name);
    }
  }
  return fields;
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
      // `enhancements` is kept read-only in Settings.fromMap for one-time
      // migration into PerfProfiles and is no longer written by toMap().
      _declaredFields(_classes(), 'Settings')..remove('enhancements'),
      reason:
          'Fields of Settings and `_fields` differ. For a new field: add it to '
          '`_fields` in test/settings_merge_test.dart (a non-default value), '
          'to the constructor, fromMap, copyWith and values of its class, and '
          'to Settings.toMap, all in lib/src/config/.',
    );
  });

  test('legacy enhancements are parsed on load but omitted from toMap', () {
    final loaded = Settings.fromMap(const {
      'fsr4_upgrade': true,
      'enhancements': {'mako': true},
    });
    expect(loaded.enhancements, {'fsr4': 'on', 'mako': 'on'});
    expect(loaded.toMap().containsKey('enhancements'), isFalse);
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
      check(Settings.fromMap(changed.toMap()), changed, 'toMap and fromMap');
      check(field.get(Settings.merge(base, base, changed)), value, 'merge');
      check(field.get(Settings.merge(base, changed, base)), value, 'merge');
    });
  }

  test('all fields together survive the file and the merge', () {
    expect(_reload(next), next);
    expect(Settings.merge(base, base, next), next);
  });

  test('untouched fields keep the concurrent (current) value', () {
    final current = base.copyWith(
      user: base.user.copyWith(name: 'disk'),
      uiScale: 1.5,
    );
    final merged = Settings.merge(base, current, base.copyWith(language: 'fr'));
    expect(merged, current.copyWith(language: 'fr'));
  });

  test('dropping the avatar clears it', () {
    final merged = Settings.merge(
      next,
      next,
      next.copyWith(user: next.user.copyWith(clearAvatar: true)),
    );
    expect(merged.user.avatar, isNull);
  });

  test('wave 2 settings default, clamp and snap hand-written values', () {
    final defaults = Settings.fromMap(const {});
    expect(defaults.home.filters, isFalse);
    expect(defaults.energy.lowBatteryWarningPercent, 15);
    expect(defaults.energy.lowControllerBatteryWarningPercent, 25);
    expect(defaults.eco.enabled, isTrue);
    expect(defaults.eco.thresholdPercent, 30);
    expect(defaults.eco.tdpWatts, 8);
    expect(defaults.eco.fpsLimit, 30);

    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 0,
      }).energy.lowBatteryWarningPercent,
      0,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 12,
      }).energy.lowBatteryWarningPercent,
      10,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 18,
      }).energy.lowBatteryWarningPercent,
      20,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 99,
      }).energy.lowBatteryWarningPercent,
      25,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': 1,
      }).energy.lowBatteryWarningPercent,
      5,
    );
    expect(
      Settings.fromMap(const {
        'low_battery_warning_percent': -5,
      }).energy.lowBatteryWarningPercent,
      15,
    );
    expect(
      Settings.fromMap(const {
        'low_controller_battery_warning_percent': 0,
      }).energy.lowControllerBatteryWarningPercent,
      0,
    );
    expect(
      Settings.fromMap(const {
        'low_controller_battery_warning_percent': 12,
      }).energy.lowControllerBatteryWarningPercent,
      10,
    );
    expect(
      Settings.fromMap(const {
        'low_controller_battery_warning_percent': -5,
      }).energy.lowControllerBatteryWarningPercent,
      25,
    );

    expect(
      Settings.fromMap(const {
        'battery_eco_threshold_percent': 2,
      }).eco.thresholdPercent,
      5,
    );
    expect(
      Settings.fromMap(const {
        'battery_eco_threshold_percent': 17,
      }).eco.thresholdPercent,
      15,
    );
    expect(
      Settings.fromMap(const {
        'battery_eco_threshold_percent': 18,
      }).eco.thresholdPercent,
      20,
    );
    expect(
      Settings.fromMap(const {
        'battery_eco_threshold_percent': 50,
      }).eco.thresholdPercent,
      30,
    );

    expect(
      Settings.fromMap(const {'battery_eco_tdp_watts': 2}).eco.tdpWatts,
      5,
    );
    expect(
      Settings.fromMap(const {'battery_eco_tdp_watts': 25}).eco.tdpWatts,
      15,
    );

    expect(
      Settings.fromMap(const {'battery_eco_fps_limit': 34}).eco.fpsLimit,
      30,
    );
    expect(
      Settings.fromMap(const {'battery_eco_fps_limit': 36}).eco.fpsLimit,
      40,
    );
    expect(
      Settings.fromMap(const {'battery_eco_fps_limit': 43}).eco.fpsLimit,
      45,
    );
    expect(
      Settings.fromMap(const {'battery_eco_fps_limit': 120}).eco.fpsLimit,
      60,
    );
  });
}
