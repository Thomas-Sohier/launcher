import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

  test('applications open the manager of the applications added by hand', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    for (var i = 0; i < 4; i++) {
      navigation.down();
    }
    expect(container.read(settingsNavProvider).category.title, 'Applications');
    expect(navigation.intoContent(), isTrue);
    expect(
      container.read(settingsNavProvider).row.action,
      SettingsRowAction.manageApplications,
    );
    expect(navigation.down(), isFalse);
  });

  test('about rows take the focus so the page can be scrolled', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    for (var i = 0; i < kSettingsSchema.length - 1; i++) {
      navigation.down();
    }
    final about = container.read(settingsNavProvider).category;
    expect(about.title, 'About');
    expect(navigation.intoContent(), isTrue);
    for (var i = 1; i < about.rows.length; i++) {
      expect(navigation.down(), isTrue);
    }
    expect(navigation.down(), isFalse);
    expect(container.read(settingsNavProvider).rowIndex, about.rows.length - 1);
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
        // The "Dock" heading (16) is skipped.
        (17, SettingsRowAction.toggleDesktopButton),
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

    for (var i = 0; i < 3; i++) {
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
    expect(navigation.down(), isTrue);
    expect(
      container.read(settingsNavProvider).row.action,
      SettingsRowAction.toggleFsr4Upgrade,
    );
    // The installed-application sources follow, the heading being skipped.
    expect(navigation.down(), isTrue);
    expect(
      container.read(settingsNavProvider).row.action,
      SettingsRowAction.toggleSteamSource,
    );
    for (var i = 0; i < 5; i++) {
      navigation.down();
    }
    expect(
      container.read(settingsNavProvider).row.action,
      SettingsRowAction.refreshAppSources,
    );
    expect(navigation.down(), isFalse);
  });

  test('every section heading is translated', () {
    const french = AppStrings('fr');
    final headings = [
      for (final category in kSettingsSchema)
        for (final row in category.rows)
          if (row.isSectionHeading) row.label,
    ];
    expect(headings, isNotEmpty);
    const sameInFrench = {'Dock'};
    final untranslated = {
      for (final heading in headings)
        if (french.text(heading) == heading) heading,
    };
    expect(untranslated.difference(sameInFrench), isEmpty);
  });
}
