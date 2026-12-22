import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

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
    final controllers = kSettingsSchema.firstWhere(
      (cat) => cat.title == 'Controllers',
    );
    expect(controllers.rows[1].action, SettingsRowAction.openControllers);
    expect(controllers.selectableRowIndexes, [0, 1]);
  });

  test('appearance choices cycle and recover from custom values', () {
    expect(nextAccentChoice(const Color(0xFF00E5FF)).label, 'Blue');
    expect(nextAccentChoice(const Color(0xFF123456)).label, 'Cyan');
    expect(nextTileRatioChoice(16 / 9).label, '3:2');
    expect(nextTileRatioChoice(1.234).label, '16:9');
    expect(nextVolumeChoice(.7), .8);
    expect(nextVolumeChoice(1), .2);
  });

  test('the library opens the manager of the applications added by hand', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    navigation.down();
    expect(container.read(settingsNavProvider).category.title, 'Library');
    expect(navigation.intoContent(), isTrue);
    final rows = container.read(settingsNavProvider).category.rows;
    final added = rows.indexWhere(
      (row) => row.action == SettingsRowAction.manageApplications,
    );
    expect(added, rows.length - 1);
    expect(rows[added].navigates, isTrue);
    while (container.read(settingsNavProvider).rowIndex != added) {
      expect(navigation.down(), isTrue);
    }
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

  test('display holds language, accent, size and tile shape', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    navigation.down();
    navigation.down();
    expect(container.read(settingsNavProvider).category.title, 'Display');
    expect(navigation.intoContent(), isTrue);
    // Without screen blanking, its row is neither shown nor focusable.
    final rows = container
        .read(settingsNavProvider)
        .category
        .rows
        .where((row) => row.isShown(screenBlanking: false))
        .toList();
    expect(
      [for (final row in rows) row.label],
      ['Language', 'Accent colour', 'Interface size', 'Tile shape'],
    );
    expect(rows[2].stepper, isNotNull);
    for (var row = 1; row < rows.length; row++) {
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, row);
    }
    expect(navigation.down(), isFalse);
  });

  test(
    'home covers the grid, the status bar and the dock, skipping headings',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final navigation = container.read(settingsNavProvider.notifier);

      for (var i = 0; i < 3; i++) {
        navigation.down();
      }
      final home = container.read(settingsNavProvider).category;
      expect(home.title, 'Home');
      expect(navigation.intoContent(), isTrue);
      // The "Grid" heading (0) is skipped.
      expect(container.read(settingsNavProvider).rowIndex, 1);
      expect(home.rows[3].stepper, isNotNull);
      expect(home.rows[4].stepper, isNotNull);
      // The "Status bar" heading (5) and the "Dock" heading (11) are skipped.
      for (final (row, action) in [
        (2, SettingsRowAction.toggleHomeOrder),
        (3, null),
        (4, null),
        (6, SettingsRowAction.cycleClock),
        (7, SettingsRowAction.toggleDate),
        (8, SettingsRowAction.toggleNetwork),
        (9, SettingsRowAction.toggleBattery),
        (10, SettingsRowAction.toggleControllerBattery),
        (12, SettingsRowAction.toggleDesktopButton),
      ]) {
        expect(navigation.down(), isTrue);
        expect(container.read(settingsNavProvider).rowIndex, row);
        expect(home.rows[row].action, action);
      }
      expect(navigation.down(), isFalse);
    },
  );

  test('audio ties the volume to the sound effects', () {
    final audio = kSettingsSchema.firstWhere((cat) => cat.title == 'Audio');
    final volume = audio.rows[1];
    expect(volume.label, 'Volume');
    expect(volume.isEnabled(const Settings()), isTrue);
    expect(volume.isEnabled(const Settings(soundEffects: false)), isFalse);
  });

  test('library sources, local folders and additions, skipping headings', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    navigation.down();
    expect(container.read(settingsNavProvider).category.title, 'Library');
    expect(navigation.intoContent(), isTrue);
    expect(
      container.read(settingsNavProvider).row.action,
      SettingsRowAction.toggleSteamSource,
    );
    final library = container.read(settingsNavProvider).category;
    final order = <SettingsRowAction?>[];
    while (navigation.down()) {
      order.add(container.read(settingsNavProvider).row.action);
    }
    expect(order, [
      SettingsRowAction.toggleCloseSteam,
      SettingsRowAction.toggleFlatpakSource,
      SettingsRowAction.toggleDesktopSource,
      SettingsRowAction.toggleEmulationSource,
      SettingsRowAction.refreshAppSources,
      SettingsRowAction.manageGameFolders,
      SettingsRowAction.rescanGameFolders,
      SettingsRowAction.toggleFsr4Upgrade,
      SettingsRowAction.manageApplications,
    ]);
    final commands = {
      for (final row in library.rows)
        if (row.isCommand) row.action,
    };
    expect(commands, {
      SettingsRowAction.refreshAppSources,
      SettingsRowAction.rescanGameFolders,
    });
  });

  test('rows opening a screen, cycling or depending on another say so', () {
    RowDef row(String label) => [
      for (final cat in kSettingsSchema) ...cat.rows,
    ].firstWhere((r) => r.label == label);
    expect(row('Picture').cycles, isTrue);
    for (final label in [
      'Choose a picture…',
      'Connected controllers',
      'Game folders',
      'Added applications',
    ]) {
      expect(row(label).navigates, isTrue, reason: label);
    }
    const steamOff = Settings(steamSource: false);
    expect(row('Close Steam after the game').isEnabled(steamOff), isFalse);
    expect(row('Close Steam after the game').description, isNotNull);
    expect(row('Tile order').description, isNotNull);
  });

  test('every section heading is translated', () {
    const french = AppStrings('fr');
    final headings = [
      for (final category in kSettingsSchema)
        for (final row in category.rows)
          if (row.isSectionHeading) row.label,
    ];
    expect(headings, isNotEmpty);
    const sameInFrench = {'Dock', 'Sources'};
    final untranslated = {
      for (final heading in headings)
        if (french.text(heading) == heading) heading,
    };
    expect(untranslated.difference(sameInFrench), isEmpty);
  });

  test('controller focus skips a row that enabledWhen turns off', () {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWithValue(const Settings(soundEffects: false)),
      ],
    );
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);
    final audio = kSettingsSchema.indexWhere((c) => c.title == 'Audio');
    final volume = kSettingsSchema[audio].rows.indexWhere(
      (r) => r.label == 'Volume',
    );

    expect(
      kSettingsSchema[audio].selectableRowIndexesFor(
        const Settings(soundEffects: false),
      ),
      isNot(contains(volume)),
    );
    expect(navigation.selectCategory(audio), isTrue);
    expect(navigation.intoContent(), isTrue);
    expect(navigation.down(), isFalse);
    expect(navigation.selectRow(volume), isFalse);
  });
}
