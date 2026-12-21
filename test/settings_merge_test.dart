import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';

void main() {
  // Every field differs from the defaults: a field missing from
  // Settings.merge would keep the `current` value and fail below.
  const base = Settings(avatar: 'a.png', background: 'bg.png');
  final next = base.copyWith(
    background: 'other.png',
    guideBinding: 'x',
    fallbackBindings: ['y'],
    accent: const Color(0xFF123456),
    cornerRadiusFraction: base.cornerRadiusFraction + 0.1,
    tileAspectRatio: base.tileAspectRatio + 0.1,
    launchTimeout: base.launchTimeout + const Duration(seconds: 1),
    closeTimeout: base.closeTimeout + const Duration(seconds: 1),
    launcherWorkspace: base.launcherWorkspace + 1,
    appWorkspace: base.appWorkspace + 1,
    launcherAppId: 'id',
    userName: 'bob',
    avatar: 'b.png',
    showClock: !base.showClock,
    showNetwork: !base.showNetwork,
    showBattery: !base.showBattery,
    showDesktopButton: !base.showDesktopButton,
    clockFormat: ClockFormat.values.firstWhere((f) => f != base.clockFormat),
    showDate: !base.showDate,
    showControllerBattery: !base.showControllerBattery,
    overscanSafeAreaFraction: base.overscanSafeAreaFraction + 0.01,
    uiScale: base.uiScale + 0.25,
    folderSources: {'zz'},
    hiddenEntryIds: {'h'},
    favoriteEntries: ['f'],
    gameFolders: ['/g'],
    homeOrder: HomeOrder.values.firstWhere((o) => o != base.homeOrder),
    homeRowLimit: base.homeRowLimit + 1,
    gridColumns: base.gridColumns + 1,
    exeRunner: 'runner',
    steamSource: !base.steamSource,
    flatpakSource: !base.flatpakSource,
    desktopSource: !base.desktopSource,
    emulationSource: !base.emulationSource,
    closeSteamAfterGame: !base.closeSteamAfterGame,
    fsr4Upgrade: !base.fsr4Upgrade,
    language: 'zz',
    soundEffects: !base.soundEffects,
    soundVolume: base.soundVolume + 0.1,
    soundDevice: 'dev',
  );

  test('the fixture changes every serialised field', () {
    final a = base.toMap();
    final b = next.toMap();
    for (final key in a.keys) {
      expect(b[key], isNot(equals(a[key])), reason: 'unchanged: $key');
    }
  });

  test('every changed field wins over current', () {
    expect(Settings.merge(base, base, next), next);
  });

  test('untouched fields keep the concurrent (current) value', () {
    final current = base.copyWith(userName: 'disk', uiScale: 2);
    final merged = Settings.merge(base, current, base.copyWith(language: 'fr'));
    expect(merged, current.copyWith(language: 'fr'));
  });

  test('dropping the avatar clears it', () {
    final merged = Settings.merge(base, base, base.copyWith(clearAvatar: true));
    expect(merged.avatar, isNull);
  });
}
