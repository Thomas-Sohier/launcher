import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/page_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

void main() {
  test('controller focus skips informational settings rows', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    // Profile: the name is typed, the picture rows follow.
    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 0);
    expect(kSettingsSchema[0].rows[0].action, SettingsRowAction.editUserName);
    expect(navigation.down(), isTrue);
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

  test('Applications is the category after Library, with its own list', () {
    final index = kSettingsSchema.indexWhere((c) => c.listsApplications);
    expect(kSettingsSchema[index - 1].title, 'Library');
    expect(kSettingsSchema[index].title, 'Applications');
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

  test('display holds accent colour, interface size and animations', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    navigation.down();
    navigation.down();
    navigation.down();
    navigation.down();
    expect(container.read(settingsNavProvider).category.title, 'Display');
    expect(navigation.intoContent(), isTrue);
    final rows = container.read(settingsNavProvider).category.rows;
    expect(
      [for (final row in rows) row.label],
      ['Accent colour', 'Interface size', 'Animations'],
    );
    expect(rows.every((row) => row.isSelectable), isTrue);
    for (var row = 1; row < rows.length; row++) {
      expect(navigation.down(), isTrue);
      final nav = container.read(settingsNavProvider);
      expect(nav.rowIndex, nav.category.rows.indexOf(rows[row]));
    }
    expect(navigation.down(), isFalse);
  });

  test('system holds language, screen off and charge limit', () {
    final systemIndex = kSettingsSchema.indexWhere((c) => c.title == 'System');
    final aboutIndex = kSettingsSchema.indexWhere((c) => c.title == 'About');
    expect(systemIndex, aboutIndex - 1);
    final system = kSettingsSchema[systemIndex];
    expect(
      [for (final row in system.rows) row.label],
      ['Language', 'Screen off', 'Charge limit'],
    );
    expect(system.selectableRowIndexesFor(const Settings()), [0]);
    expect(
      system.selectableRowIndexesFor(
        const Settings(),
        screenBlanking: true,
        chargeLimit: true,
      ),
      [0, 1, 2],
    );
  });

  test(
    'home covers the grid, the status bar and the dock, skipping headings',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final navigation = container.read(settingsNavProvider.notifier);

      for (var i = 0; i < 5; i++) {
        navigation.down();
      }
      final home = container.read(settingsNavProvider).category;
      expect(home.title, 'Home');
      expect(navigation.intoContent(), isTrue);
      // The "Grid" heading (0) is skipped.
      expect(container.read(settingsNavProvider).rowIndex, 1);
      for (final row in [1, 2, 3, 4, 5, 7]) {
        expect(home.rows[row].editor, isNotNull);
      }
      // The "Status bar" heading (6) and the "Dock" heading (12) are skipped.
      for (final (row, action) in [
        (2, null),
        (3, null),
        (4, null),
        (5, null),
        (7, null),
        (8, SettingsRowAction.toggleDate),
        (9, SettingsRowAction.toggleNetwork),
        (10, SettingsRowAction.toggleBattery),
        (11, SettingsRowAction.toggleControllerBattery),
        (13, SettingsRowAction.toggleDesktopButton),
      ]) {
        expect(navigation.down(), isTrue);
        expect(container.read(settingsNavProvider).rowIndex, row);
        expect(home.rows[row].action, action);
      }
      expect(navigation.down(), isFalse);
    },
  );

  test('audio ties the effect volume to the sound effects', () {
    final audio = kSettingsSchema.firstWhere((cat) => cat.title == 'Audio');
    final volume = audio.rows[1];
    expect(volume.label, 'Effect volume');
    expect(volume.isEnabled(const Settings()), isTrue);
    expect(volume.isEnabled(const Settings(soundEffects: false)), isFalse);
  });

  test('library sources and local folders, skipping headings', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    navigation.down();
    expect(container.read(settingsNavProvider).category.title, 'Library');
    expect(navigation.intoContent(), isTrue);
    expect(
      container.read(settingsNavProvider).row!.action,
      SettingsRowAction.toggleSteamSource,
    );
    final library = container.read(settingsNavProvider).category;
    final order = <SettingsRowAction?>[];
    while (navigation.down()) {
      order.add(container.read(settingsNavProvider).row!.action);
    }
    expect(order, [
      SettingsRowAction.toggleCloseSteam,
      SettingsRowAction.toggleFlatpakSource,
      SettingsRowAction.toggleDesktopSource,
      SettingsRowAction.toggleEmulationSource,
      SettingsRowAction.refreshAppSources,
      SettingsRowAction.manageGameFolders,
      SettingsRowAction.rescanGameFolders,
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
    const sameInFrench = {'Dock', 'Sources', 'FSR 4', 'MAKO'};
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
      (r) => r.label == 'Effect volume',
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

  test('pageUp and pageDown jump selectable rows and clamp at ends', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    // Home has 11 selectable rows: [1, 2, 3, 4, 5, 7, 8, 9, 10, 11, 13].
    final home = kSettingsSchema.indexWhere((c) => c.title == 'Home');
    expect(navigation.selectCategory(home), isTrue);

    // Ignored on the sidebar.
    expect(navigation.pageDown(), isFalse);
    expect(navigation.pageUp(), isFalse);

    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    expect(navigation.pageUp(), isFalse);

    // 5 selectable rows down skips heading 6: index 0 -> 5 (row 7).
    expect(navigation.pageDown(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 7);

    // Another 5 selectable rows down lands on the last row (row 13).
    expect(navigation.pageDown(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 13);
    expect(navigation.pageDown(), isFalse);

    // 5 selectable rows up from row 13 lands on row 7.
    expect(navigation.pageUp(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 7);

    // Clamps to first selectable row (row 1).
    expect(navigation.pageUp(10), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 1);
  });

  test('SettingsInput maps L2/R2 to paging and left on sub-pages bumps', () {
    final sounds = _RecordingSounds();
    final container = ProviderContainer(
      overrides: [soundEffectsProvider.overrideWithValue(sounds)],
    );
    addTearDown(container.dispose);

    final settingsRef = container.read(_testRefProvider);
    final input = SettingsInput(settingsRef, _NoopRoutes());
    final navigation = container.read(settingsNavProvider.notifier);

    final home = kSettingsSchema.indexWhere((c) => c.title == 'Home');
    navigation
      ..selectCategory(home)
      ..intoContent();

    input.handle(NavKey.r2);
    expect(container.read(settingsNavProvider).rowIndex, 7);
    expect(sounds.played.last, SoundEffect.move);

    input.handle(NavKey.l2);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    expect(sounds.played.last, SoundEffect.move);

    input.handle(NavKey.l2);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    expect(sounds.played.last, SoundEffect.boundary);

    // On a sub-page, left bumps without closing; B closes it.
    final library = kSettingsSchema.indexWhere((c) => c.title == 'Library');
    navigation
      ..selectCategory(library)
      ..intoContent()
      ..openGameFolders();
    expect(
      container.read(settingsNavProvider).subPage,
      isA<GameFoldersSubPage>(),
    );

    input.handle(NavKey.left);
    expect(
      container.read(settingsNavProvider).subPage,
      isA<GameFoldersSubPage>(),
    );
    expect(sounds.played.last, SoundEffect.boundary);

    input.handle(NavKey.b);
    expect(container.read(settingsNavProvider).subPage, isNull);
    expect(sounds.played.last, SoundEffect.back);
  });
}

final _testRefProvider = Provider<Ref>((ref) => ref);

class _RecordingSounds extends SoundEffects {
  final played = <SoundEffect>[];

  @override
  void play(SoundEffect effect) => played.add(effect);
}

class _NoopRoutes implements ShellRoutes {
  @override
  void openSettings() {}

  @override
  void leaveSettings() {}

  @override
  void openControllers() {}

  @override
  void leaveControllers() {}
}
