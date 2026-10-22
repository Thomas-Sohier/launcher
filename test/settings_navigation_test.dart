import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';

void main() {
  test('controller focus skips informational settings rows', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 0);

    expect(navigation.down(), isFalse);
    expect(container.read(settingsNavProvider).rowIndex, 0);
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

    navigation.down();
    navigation.down();
    navigation.down();
    navigation.down();
    expect(container.read(settingsNavProvider).category.title, 'About');
    expect(navigation.intoContent(), isFalse);
  });

  test('moonlight exposes application and refresh actions', () {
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
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 4);
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 5);
  });

  test(
    'appearance includes language, home organisation, tile order and status bar, skipping headings',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final navigation = container.read(settingsNavProvider.notifier);

      navigation.down();
      expect(navigation.intoContent(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 0);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 1);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 2);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 3);
      expect(kSettingsSchema[1].rows[2].label, 'Interface size');
      expect(kSettingsSchema[1].rows[2].stepper, isNotNull);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 4);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 5);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 7);
      expect(
        kSettingsSchema[1].rows[7].action,
        SettingsRowAction.cycleFolderSources,
      );
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 8);
      expect(
        kSettingsSchema[1].rows[8].action,
        SettingsRowAction.toggleHomeOrder,
      );
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, 9);
      expect(kSettingsSchema[1].rows[9].stepper, isNotNull);
      // The "Status bar" heading (10) is skipped too.
      for (final (row, action) in [
        (11, SettingsRowAction.cycleClock),
        (12, SettingsRowAction.toggleDate),
        (13, SettingsRowAction.toggleNetwork),
        (14, SettingsRowAction.toggleControllerBattery),
      ]) {
        expect(navigation.down(), isTrue);
        expect(container.read(settingsNavProvider).rowIndex, row);
        expect(kSettingsSchema[1].rows[row].action, action);
      }
      expect(navigation.down(), isFalse);
    },
  );

  test('games manage folders and rescan, skipping informational rows', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    navigation.down();
    navigation.down();
    navigation.down();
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
}
