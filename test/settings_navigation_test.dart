import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
    expect(kSettingsSchema[0].rows[1].editor, isNotNull);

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

  test('display holds language, accent, size, tile shape and animations', () {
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
      [
        'Language',
        'Accent colour',
        'Interface size',
        'Tile shape',
        'Animations',
      ],
    );
    // Every row but the on/off one is edited with the arrows.
    expect(rows.every((row) => row.isSelectable), isTrue);
    for (var row = 1; row < rows.length; row++) {
      expect(navigation.down(), isTrue);
      final nav = container.read(settingsNavProvider);
      expect(nav.rowIndex, nav.category.rows.indexOf(rows[row]));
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
      for (final row in [1, 2, 3, 4, 6]) {
        expect(home.rows[row].editor, isNotNull);
      }
      // The "Status bar" heading (5) and the "Dock" heading (11) are skipped.
      for (final (row, action) in [
        (2, null),
        (3, null),
        (4, null),
        (6, null),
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

  test(
    'rows opening a screen, edited in place or depending on another say so',
    () {
      RowDef row(String label) => [
        for (final cat in kSettingsSchema) ...cat.rows,
      ].firstWhere((r) => r.label == label);
      expect(row('Picture').editor, isNotNull);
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
      expect(row('Tile order').description, isNotNull);
    },
  );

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
