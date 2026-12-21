import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

void main() {
  test('controller focus skips informational settings rows', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    // Profile: "Name" is informational, the picture rows follow.
    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    expect(kSettingsSchema[0].rows[1].action, SettingsRowAction.cycleAvatar);

    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 2);
    expect(
      kSettingsSchema[0].rows[2].action,
      SettingsRowAction.pickAvatarPicture,
    );

    expect(navigation.down(), isFalse);
    expect(container.read(settingsNavProvider).rowIndex, 2);

    // Controllers: the whole category is reachable now that the count row
    // opens the Controllers page.
    expect(
      kSettingsSchema[1].rows[1].action,
      SettingsRowAction.openControllers,
    );
    expect(kSettingsSchema[1].selectableRowIndexes, [0, 1]);
  });

  test('appearance choices cycle and recover from custom values', () {
    expect(nextAccentChoice(const Color(0xFF00E5FF)).label, 'Blue');
    expect(nextAccentChoice(const Color(0xFF123456)).label, 'Cyan');
    expect(nextTileRatioChoice(16 / 9).label, '3:2');
    expect(nextTileRatioChoice(1.234).label, '16:9');
    expect(nextVolumeChoice(.7), .8);
    expect(nextVolumeChoice(1), .2);
  });

  test('about is informational and cannot receive content focus', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    for (var i = 0; i < kSettingsSchema.length - 1; i++) {
      navigation.down();
    }
    expect(container.read(settingsNavProvider).category.title, 'About');
    expect(navigation.intoContent(), isFalse);
  });

  test('moonlight walks its sections and exposes every action', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    navigation.down();
    navigation.down();
    navigation.down();
    expect(navigation.intoContent(), isTrue);
    // The "Host" heading (0) is skipped, the first row is the discovery one.
    expect(container.read(settingsNavProvider).rowIndex, 1);
    for (final (row, action) in [
      (1, SettingsRowAction.discoverMoonlightHost),
      (2, SettingsRowAction.cycleMoonlightHost),
      (3, SettingsRowAction.pairMoonlightHost),
      (4, SettingsRowAction.cycleMoonlightApplication),
      (5, SettingsRowAction.refreshMoonlightCatalog),
      (7, SettingsRowAction.cycleMoonlightProfile),
      (8, SettingsRowAction.cycleMoonlightCodec),
      (9, SettingsRowAction.toggleMoonlightHdr),
      (10, SettingsRowAction.cycleMoonlightRotation),
      (11, SettingsRowAction.cycleMoonlightRemote),
      (12, SettingsRowAction.toggleMoonlightLocalAudio),
      (13, SettingsRowAction.cycleMoonlightSurround),
      (15, SettingsRowAction.toggleMoonlightMouseEmulation),
      (17, SettingsRowAction.toggleMoonlightGameSettings),
      (18, SettingsRowAction.toggleMoonlightUnsupported),
      (19, SettingsRowAction.toggleMoonlightQuitAfter),
      (20, SettingsRowAction.toggleMoonlightViewOnly),
      (21, SettingsRowAction.toggleMoonlightWindowed),
      (22, SettingsRowAction.cycleMoonlightPlatform),
      (23, SettingsRowAction.cycleMoonlightLogLevel),
    ]) {
      expect(container.read(settingsNavProvider).rowIndex, row);
      expect(kSettingsSchema[3].rows[row].action, action);
      // Nothing after the last row.
      if (row == 23) break;
      expect(navigation.down(), isTrue);
    }
    expect(navigation.down(), isFalse);
  });

  test(
    'appearance includes language, home organisation, tile order and status bar, skipping headings',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final navigation = container.read(settingsNavProvider.notifier);

      navigation.down();
      navigation.down();
      expect(navigation.intoContent(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 0);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 1);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 2);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 3);
      expect(kSettingsSchema[2].rows[2].label, 'Interface size');
      expect(kSettingsSchema[2].rows[2].stepper, isNotNull);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 4);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 5);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 7);
      expect(
        kSettingsSchema[2].rows[7].action,
        SettingsRowAction.cycleFolderSources,
      );
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 8);
      expect(
        kSettingsSchema[2].rows[8].action,
        SettingsRowAction.toggleHomeOrder,
      );
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 9);
      expect(kSettingsSchema[2].rows[9].stepper, isNotNull);
      // The "Status bar" heading (10) is skipped too.
      for (final (row, action) in [
        (11, SettingsRowAction.cycleClock),
        (12, SettingsRowAction.toggleDate),
        (13, SettingsRowAction.toggleNetwork),
        (14, SettingsRowAction.toggleBattery),
        (15, SettingsRowAction.toggleControllerBattery),
      ]) {
        expect(navigation.down(), isTrue);
        expect(container.read(settingsNavProvider).rowIndex, row);
        expect(kSettingsSchema[2].rows[row].action, action);
      }
      expect(navigation.down(), isFalse);
    },
  );

  test('games manage folders and rescan, skipping informational rows', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    for (var i = 0; i < 4; i++) {
      navigation.down();
    }
    expect(container.read(settingsNavProvider).category.title, 'Games');
    expect(navigation.intoContent(), isTrue);
    expect(
      container.read(settingsNavProvider).row.action,
      SettingsRowAction.manageGameFolders,
    );
    expect(navigation.down(), isTrue);
    expect(
      container.read(settingsNavProvider).row.action,
      SettingsRowAction.rescanGameFolders,
    );
    expect(navigation.down(), isFalse);
  });

  test('moonlight rows read as words, never as identifiers', () {
    const english = AppStrings('en');
    const french = AppStrings('fr');
    final view = SettingsView(
      guideBinding: Binding.guideButton(),
      gamepadCount: 1,
      streamProfile: const MoonlightProfile(
        id: 'p',
        label: '1080p',
        width: 1920,
        height: 1080,
        fps: 60,
        bitrateKbps: 20000,
        codec: MoonlightCodec.av1,
        remote: MoonlightRemote.no,
        surround: MoonlightSurround.sevenOne,
        platform: MoonlightPlatform.x11Vdpau,
        logLevel: MoonlightLogLevel.verbose,
      ),
    );
    final rows = {
      for (final row in kSettingsSchema[3].rows)
        if (row.value case final value?) row.label: value,
    };
    String read(String label, AppStrings strings) {
      final value = rows[label];
      expect(value, isNotNull, reason: 'no value row named $label');
      return value!(view, const Settings(), strings);
    }

    expect(read('Codec', english), 'AV1');
    expect(read('Platform', english), 'x11-vdpau');
    expect(read('Logs', english), 'Verbose');
    expect(read('WAN optimisation', english), 'Off');
    expect(read('Surround', english), '7.1');
    expect(read('Logs', french), 'Verbeux');
    expect(read('WAN optimisation', french), 'Non');
  });

  test('every section heading is translated', () {
    const french = AppStrings('fr');
    final headings = [
      for (final category in kSettingsSchema)
        for (final row in category.rows)
          if (row.isSectionHeading) row.label,
    ];
    expect(headings, isNotEmpty);
    // "Stream" is the word used in both languages.
    const sameInFrench = {'Stream'};
    final untranslated = {
      for (final heading in headings)
        if (french.text(heading) == heading) heading,
    };
    expect(untranslated.difference(sameInFrench), isEmpty);
  });
}
