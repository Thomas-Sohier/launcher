import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/page_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/models/charge_limit.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';

void main() {
  test('sidebar defines 4 zones and 11 categories in the approved order', () {
    expect(
      [for (final cat in kSettingsSchema) (cat.zone, cat.title)],
      [
        ('Interface', 'Profile'),
        ('Interface', 'Appearance'),
        ('Interface', 'Home'),
        ('Interface', 'Audio'),
        ('Games & apps', 'Performance & game profiles'),
        ('Games & apps', 'Library'),
        ('Games & apps', 'Applications'),
        ('Hardware & power', 'Controllers'),
        ('Hardware & power', 'Power & display'),
        ('System', 'Connections'),
        ('System', 'System'),
      ],
    );
  });

  test('controller focus skips headings and informational settings rows', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    // Profile: heading (0) skipped; name, picture, choose a picture follow.
    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    expect(kSettingsSchema[0].rows[1].action, SettingsRowAction.editUserName);
    expect(navigation.down(), isTrue);
    expect(kSettingsSchema[0].rows[2].editor, isNotNull);

    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 3);
    expect(
      kSettingsSchema[0].rows[3].action,
      SettingsRowAction.pickAvatarPicture,
    );

    // Heading "Activity" (4) is skipped; Activity statistics (5) follows.
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 5);
    expect(
      kSettingsSchema[0].rows[5].action,
      SettingsRowAction.openActivityStats,
    );

    expect(navigation.down(), isFalse);
    expect(container.read(settingsNavProvider).rowIndex, 5);

    // Controllers: Devices heading (0), Connected controllers (1), Guide (2),
    // Virtual controller (3), Feedback & lighting heading (4), Vibration (5),
    // Joystick LEDs (6).
    final controllers = kSettingsSchema.firstWhere(
      (cat) => cat.title == 'Controllers',
    );
    expect(controllers.rows[1].action, SettingsRowAction.openControllers);
    expect(controllers.selectableRowIndexesFor(const Settings()), [1, 2]);
    expect(
      controllers.selectableRowIndexesFor(
        const Settings(),
        const MachineCapabilities(hasControllerProfile: true),
      ),
      [1, 2, 3],
    );
    expect(
      controllers.selectableRowIndexesFor(
        const Settings(),
        const MachineCapabilities(
          hasControllerProfile: true,
          rumbleControl: true,
          ledControl: true,
        ),
      ),
      [1, 2, 3, 5, 6],
    );
  });

  test('empty section headings are hidden automatically', () {
    final controllers = kSettingsSchema.firstWhere(
      (cat) => cat.title == 'Controllers',
    );
    final feedbackHeading = controllers.rows.indexWhere(
      (r) => r.label == 'Feedback & lighting',
    );
    expect(
      isRowVisibleInList(
        controllers.rows,
        feedbackHeading,
        const MachineCapabilities(),
      ),
      isFalse,
    );
    expect(
      isRowVisibleInList(
        controllers.rows,
        feedbackHeading,
        const MachineCapabilities(rumbleControl: true),
      ),
      isTrue,
    );
    expect(
      isRowVisibleInList(
        controllers.rows,
        feedbackHeading,
        const MachineCapabilities(ledControl: true),
      ),
      isTrue,
    );

    final power = kSettingsSchema.firstWhere(
      (cat) => cat.title == 'Power & display',
    );
    final sleepHeading = power.rows.indexWhere((r) => r.label == 'Sleep');
    final batteryHeading = power.rows.indexWhere((r) => r.label == 'Battery');
    expect(
      isRowVisibleInList(power.rows, sleepHeading, const MachineCapabilities()),
      isFalse,
    );
    // Controller low battery warning has no host battery guard so desktop PCs
    // with wireless controllers can always configure it.
    expect(
      isRowVisibleInList(
        power.rows,
        batteryHeading,
        const MachineCapabilities(),
      ),
      isTrue,
    );
    expect(
      isRowVisibleInList(
        power.rows,
        sleepHeading,
        const MachineCapabilities(screenBlanking: true),
      ),
      isTrue,
    );
    expect(
      isRowVisibleInList(
        power.rows,
        batteryHeading,
        const MachineCapabilities(screenBlanking: true),
      ),
      isTrue,
    );
    expect(
      isRowVisibleInList(
        power.rows,
        batteryHeading,
        const MachineCapabilities(hasBattery: true),
      ),
      isTrue,
    );
    expect(
      isRowVisibleInList(
        power.rows,
        sleepHeading,
        const MachineCapabilities(hasBattery: true),
      ),
      isFalse,
    );
  });

  test(
    'Power & display category stays visible for controller low battery warning',
    () {
      final powerIndex = kSettingsSchema.indexWhere(
        (cat) => cat.title == 'Power & display',
      );
      final controllersIndex = kSettingsSchema.indexWhere(
        (cat) => cat.title == 'Controllers',
      );

      expect(kSettingsSchema[powerIndex].isShown(), isTrue);
      expect(
        kSettingsSchema[powerIndex].isShown(
          const MachineCapabilities(screenBlanking: true),
        ),
        isTrue,
      );
      expect(
        kSettingsSchema[powerIndex].isShown(
          const MachineCapabilities(chargeLimit: true),
        ),
        isTrue,
      );
      expect(
        kSettingsSchema[powerIndex].isShown(
          const MachineCapabilities(hasBattery: true),
        ),
        isTrue,
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final navigation = container.read(settingsNavProvider.notifier);

      expect(navigation.selectCategory(controllersIndex), isTrue);
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).categoryIndex, powerIndex);
      expect(navigation.intoContent(), isTrue);
      expect(
        container.read(settingsNavProvider).row!.label,
        'Controller low battery warning',
      );
    },
  );

  test('Power & display category is reachable when hardware supports it', () {
    final powerIndex = kSettingsSchema.indexWhere(
      (cat) => cat.title == 'Power & display',
    );
    final controllersIndex = kSettingsSchema.indexWhere(
      (cat) => cat.title == 'Controllers',
    );
    final container = ProviderContainer(
      overrides: [
        screenPowerPortProvider.overrideWithValue(_FakeScreenPower()),
        batteryStatusProvider.overrideWith(
          () => _FakeBattery(const BatteryStatus(percent: 60)),
        ),
        chargeLimitProvider.overrideWith(_FakeChargeLimit.new),
      ],
    );
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    expect(navigation.selectCategory(controllersIndex), isTrue);
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).categoryIndex, powerIndex);
    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).row!.label, 'Screen off');
  });

  group('the cursor leaves a row that goes away', () {
    int category(String title) =>
        kSettingsSchema.indexWhere((cat) => cat.title == title);

    /// Battery-powered machine, with or without screen blanking.
    ProviderContainer machine({bool blanking = false}) {
      final container = ProviderContainer(
        overrides: [
          if (blanking)
            screenPowerPortProvider.overrideWithValue(_FakeScreenPower()),
          batteryStatusProvider.overrideWith(
            () => _FakeBattery(const BatteryStatus(percent: 60)),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    /// On the low battery warning, setting it or not, then the battery goes
    /// away.
    Future<SettingsNavState> loseBattery(
      ProviderContainer container, {
      bool editing = true,
    }) async {
      final navigation = container.read(settingsNavProvider.notifier);
      SettingsNavState nav() => container.read(settingsNavProvider);
      expect(navigation.selectCategory(category('Power & display')), isTrue);
      expect(navigation.intoContent(), isTrue);
      while (nav().row!.label != 'Low battery warning') {
        expect(navigation.down(), isTrue);
      }
      if (editing) expect(navigation.startEditing(0), isTrue);

      (container.read(batteryStatusProvider.notifier) as _FakeBattery).set(
        null,
      );
      await Future<void>.delayed(Duration.zero);
      return nav();
    }

    test(
      'the category hides battery-only rows when battery goes away',
      () async {
        final nav = await loseBattery(machine());

        expect(nav.category.title, 'Power & display');
        expect(nav.editValue, isNull);
        expect(nav.row!.label, 'Controller low battery warning');
      },
    );

    test('the row goes away, the category stays', () async {
      final nav = await loseBattery(machine(blanking: true));

      expect(nav.category.title, 'Power & display');
      expect(nav.editValue, isNull);
      expect(nav.row!.label, 'Smart dock mode');
    });

    test('also while only browsing', () async {
      final nav = await loseBattery(machine(blanking: true), editing: false);

      expect(nav.category.title, 'Power & display');
      expect(nav.row!.label, 'Smart dock mode');
    });

    test('a read-only page stays open', () async {
      final container = machine(blanking: true);
      final navigation = container.read(settingsNavProvider.notifier);
      SettingsNavState nav() => container.read(settingsNavProvider);
      expect(navigation.selectCategory(category('System')), isTrue);
      expect(navigation.intoContent(), isTrue);
      while (nav().row!.label != 'System information') {
        expect(navigation.down(), isTrue);
      }
      expect(navigation.openSubMenu(), isTrue);
      final opened = nav();

      (container.read(batteryStatusProvider.notifier) as _FakeBattery).set(
        null,
      );
      await Future<void>.delayed(Duration.zero);

      expect(nav(), opened);
    });

    test('the pad that brought the row is unplugged', () async {
      final rumble = _FakeRumble();
      final container = ProviderContainer(
        overrides: [
          rumblePortProvider.overrideWithValue(rumble),
          connectedGamepadsProvider.overrideWith(
            (ref) => ref.watch(_padsProvider),
          ),
        ],
      );
      addTearDown(container.dispose);
      final navigation = container.read(settingsNavProvider.notifier);
      SettingsNavState nav() => container.read(settingsNavProvider);
      expect(navigation.selectCategory(category('Controllers')), isTrue);
      expect(navigation.intoContent(), isTrue);
      while (nav().row!.label != 'Vibration') {
        expect(navigation.down(), isTrue);
      }
      expect(navigation.startEditing(0), isTrue);

      rumble.available = false;
      container.read(_padsProvider.notifier).unplug();
      await Future<void>.delayed(Duration.zero);

      expect(nav().editValue, isNull);
      expect(nav().row!.label, isNot('Vibration'));
    });
  });

  test('Guide button row is hidden when backend cannot learn bindings', () {
    final controllersIndex = kSettingsSchema.indexWhere(
      (cat) => cat.title == 'Controllers',
    );
    final controllers = kSettingsSchema[controllersIndex];
    final guideIndex = controllers.rows.indexWhere(
      (r) => r.label == 'Guide button',
    );
    expect(
      controllers.rows[guideIndex].isShown(
        const MachineCapabilities(canLearnGuide: false),
      ),
      isFalse,
    );
    expect(
      controllers.selectableRowIndexesFor(
        const Settings(),
        const MachineCapabilities(canLearnGuide: false),
      ),
      [1],
    );
    expect(
      controllers.selectableRowIndexesFor(
        const Settings(),
        const MachineCapabilities(
          canLearnGuide: false,
          hasControllerProfile: true,
        ),
      ),
      [1, 3],
    );
    expect(controllers.selectableRowIndexesFor(const Settings()), [1, 2]);

    final container = ProviderContainer(
      overrides: [inputServiceProvider.overrideWithValue(_NoLearnInput())],
    );
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);
    expect(navigation.selectCategory(controllersIndex), isTrue);
    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    expect(navigation.down(), isFalse);
    expect(navigation.selectRow(guideIndex), isFalse);
  });

  test('Applications is the category after Library, with its own list', () {
    final index = kSettingsSchema.indexWhere((c) => c.listsApplications);
    expect(kSettingsSchema[index - 1].title, 'Library');
    expect(kSettingsSchema[index].title, 'Applications');
  });

  test('System information sub-menu is browsable read-only with A hidden', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);
    final systemIndex = kSettingsSchema.indexWhere((c) => c.title == 'System');
    final infoIndex = kSettingsSchema[systemIndex].rows.indexWhere(
      (r) => r.label == 'System information',
    );

    expect(navigation.selectCategory(systemIndex), isTrue);
    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).row!.label, 'Language');
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).row!.label, 'Software update');
    expect(
      container.read(settingsNavProvider).row!.action,
      SettingsRowAction.checkOrInstallUpdate,
    );
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).row!.label, 'Update channel');
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, infoIndex);
    expect(
      container.read(settingsNavProvider).row!.label,
      'System information',
    );

    final openHints = settingsHints(
      container.read(settingsNavProvider),
      const SettingsStructure(),
      const Settings(),
      const AppStrings('en'),
    );
    expect(openHints.any((h) => h.button == 'A' && h.label == 'Open'), isTrue);

    expect(navigation.openSubMenu(), isTrue);
    final subState = container.read(settingsNavProvider);
    expect(subState.subPage, SubMenuSubPage(infoIndex));
    expect(subState.rowIndex, 0);
    expect(subState.row!.label, 'Machine');

    final infoHints = settingsHints(
      subState,
      const SettingsStructure(),
      const Settings(),
      const AppStrings('en'),
    );
    expect(infoHints.any((h) => h.button == 'A'), isFalse);
    expect(infoHints.any((h) => h.button == 'B' && h.label == 'Back'), isTrue);

    final info = kSettingsSchema[systemIndex].rows[infoIndex];
    for (var i = 1; i < info.subRows.length; i++) {
      expect(navigation.down(), isTrue);
    }
    expect(navigation.down(), isFalse);
    expect(
      container.read(settingsNavProvider).rowIndex,
      info.subRows.length - 1,
    );

    expect(navigation.closeSubPage(), isTrue);
    expect(container.read(settingsNavProvider).subPage, isNull);
    expect(container.read(settingsNavProvider).rowIndex, infoIndex);
  });

  test('generic sub-menu supports A open, edit inside, and B return', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final settingsRef = container.read(_testRefProvider);
    final input = SettingsInput(settingsRef, _NoopRoutes());
    final navigation = container.read(settingsNavProvider.notifier);

    final homeIndex = kSettingsSchema.indexWhere((c) => c.title == 'Home');
    final statusBarIndex = kSettingsSchema[homeIndex].rows.indexWhere(
      (r) => r.label == 'Status bar',
    );
    navigation
      ..selectCategory(homeIndex)
      ..intoContent()
      ..selectRow(statusBarIndex);

    input.handle(NavKey.a);
    final inside = container.read(settingsNavProvider);
    expect(inside.subPage, SubMenuSubPage(statusBarIndex));
    expect(inside.row!.label, 'Clock');

    // Edit Clock inside the sub-menu.
    input.handle(NavKey.a);
    expect(container.read(settingsNavProvider).editValue, 0);
    input.handle(NavKey.right);
    expect(container.read(settingsNavProvider).editValue, 1);
    input.handle(NavKey.b);
    expect(container.read(settingsNavProvider).editValue, isNull);
    expect(container.read(settingsNavProvider).subPage, isNotNull);

    // Navigate down to Controller battery, then B returns to Status bar.
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).row!.label, 'Date');
    input.handle(NavKey.b);
    expect(container.read(settingsNavProvider).subPage, isNull);
    expect(container.read(settingsNavProvider).rowIndex, statusBarIndex);
  });

  test('sub-menu summaries format cleanly in EN and FR', () {
    final view = SettingsView(
      guideBinding: Binding.guideButton(),
      gamepadCount: 1,
    );
    const en = AppStrings('en');
    const fr = AppStrings('fr');

    expect(statusBarSummary(view, const Settings(), en), '24-hour · 3 items');
    expect(statusBarSummary(view, const Settings(), fr), '24 h · 3 éléments');
    expect(
      statusBarSummary(
        view,
        const Settings(
          statusBar: StatusBarSettings(showClock: false, showDate: true),
        ),
        en,
      ),
      'Hidden · 4 items',
    );
    expect(
      statusBarSummary(
        view,
        const Settings(
          statusBar: StatusBarSettings(showClock: false, showDate: true),
        ),
        fr,
      ),
      'Masquée · 4 éléments',
    );
    expect(
      statusBarSummary(
        view,
        const Settings(
          statusBar: StatusBarSettings(
            showClock: false,
            showDate: true,
            showNetwork: false,
            showBattery: false,
            showControllerBattery: false,
          ),
        ),
        fr,
      ),
      'Masquée · 1 élément',
    );

    expect(automaticSourcesSummary(view, const Settings(), en), '3 active');
    expect(automaticSourcesSummary(view, const Settings(), fr), '3 actives');
    expect(
      automaticSourcesSummary(
        view,
        const Settings(sources: SourcesSettings(desktop: true)),
        en,
      ),
      '4 active',
    );
    expect(
      automaticSourcesSummary(
        view,
        const Settings(sources: SourcesSettings(desktop: true)),
        fr,
      ),
      '4 actives',
    );
    expect(
      automaticSourcesSummary(
        view,
        const Settings(
          sources: SourcesSettings(
            steam: false,
            flatpak: false,
            emulation: false,
          ),
        ),
        en,
      ),
      'None',
    );
    expect(
      automaticSourcesSummary(
        view,
        const Settings(
          sources: SourcesSettings(flatpak: false, emulation: false),
        ),
        fr,
      ),
      '1 active',
    );

    expect(autoEcoSummary(view, const Settings(), en), 'Off');
    expect(
      autoEcoSummary(
        view,
        const Settings(eco: BatteryEcoSettings(enabled: true)),
        en,
      ),
      '≤ 15 % · 10 W · 30 FPS',
    );
    expect(
      autoEcoSummary(
        view,
        const Settings(
          eco: BatteryEcoSettings(
            enabled: true,
            thresholdPercent: 20,
            tdpWatts: 12,
            fpsLimit: 40,
          ),
        ),
        en,
      ),
      '≤ 20 % · 12 W · 40 FPS',
    );
  });

  test('appearance holds accent, size, animations and quick menu', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    navigation.down();
    expect(container.read(settingsNavProvider).category.title, 'Appearance');
    expect(navigation.intoContent(), isTrue);
    final rows = container.read(settingsNavProvider).category.rows;
    expect(
      [for (final row in rows) row.label],
      [
        'Theme & readability',
        'Accent colour',
        'Interface size',
        'Animations',
        'Complete quick menu',
      ],
    );
    final shown = container
        .read(settingsNavProvider)
        .category
        .selectableRowIndexesFor(const Settings());
    expect(shown, [1, 2, 3, 4]);
    for (var row = 1; row < shown.length; row++) {
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, shown[row]);
    }
    expect(navigation.down(), isFalse);
  });

  test('power & display holds sleep and battery rows', () {
    final power = kSettingsSchema.firstWhere(
      (c) => c.title == 'Power & display',
    );
    expect(
      [for (final row in power.rows) row.label],
      [
        'Sleep',
        'Screen off',
        'Auto sleep',
        'Smart dock mode',
        'Battery',
        'Charge limit',
        'Low battery warning',
        'Controller low battery warning',
        'Auto eco mode',
        'AC / Battery profile',
      ],
    );
    expect(power.selectableRowIndexesFor(const Settings()), [7]);
    expect(
      power.selectableRowIndexesFor(
        const Settings(),
        const MachineCapabilities(screenBlanking: true, chargeLimit: true),
      ),
      [1, 3, 5, 7],
    );
    expect(
      power.selectableRowIndexesFor(
        const Settings(),
        const MachineCapabilities(
          screenBlanking: true,
          chargeLimit: true,
          hasBattery: true,
        ),
      ),
      [1, 2, 3, 5, 6, 7, 8, 9],
    );
    final ecoRow = power.rows.firstWhere((r) => r.label == 'Auto eco mode');
    expect(
      ecoRow.selectableSubRowIndexesFor(
        const Settings(),
        const MachineCapabilities(hasBattery: true),
      ),
      [0],
    );
    expect(
      ecoRow.selectableSubRowIndexesFor(
        const Settings(eco: BatteryEcoSettings(enabled: true)),
        const MachineCapabilities(hasBattery: true),
      ),
      [0, 1, 2, 3],
    );
  });

  test('home covers layout, grid density and screen elements', () async {
    final container = ProviderContainer(
      overrides: [
        desktopModePortProvider.overrideWithValue(
          const _FakeDesktopMode(available: true),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(desktopModeAvailableProvider.future);
    final navigation = container.read(settingsNavProvider.notifier);

    final homeIndex = kSettingsSchema.indexWhere((c) => c.title == 'Home');
    expect(navigation.selectCategory(homeIndex), isTrue);
    final home = container.read(settingsNavProvider).category;
    expect(navigation.intoContent(), isTrue);
    // "Layout" heading (0) is skipped.
    expect(container.read(settingsNavProvider).rowIndex, 1);
    for (final (row, label) in [
      (2, 'Tile order'),
      (3, 'Tile shape'),
      (4, 'Home filters'),
      (6, 'Tiles per row'),
      (7, 'Grid columns'),
      (9, 'Status bar'),
      (10, 'Desktop button'),
    ]) {
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, row);
      expect(home.rows[row].label, label);
    }
    expect(navigation.down(), isFalse);
  });

  test('Desktop button row is hidden when desktop mode is unavailable', () {
    final home = kSettingsSchema.firstWhere((c) => c.title == 'Home');
    final desktopIndex = home.rows.indexWhere(
      (r) => r.label == 'Desktop button',
    );
    expect(home.rows[desktopIndex].isShown(), isFalse);
    expect(
      home.rows[desktopIndex].isShown(
        const MachineCapabilities(hasDesktopMode: true),
      ),
      isTrue,
    );
  });

  test('audio ties the effect volume to the sound effects', () {
    final audio = kSettingsSchema.firstWhere((cat) => cat.title == 'Audio');
    final volume = audio.rows.firstWhere((r) => r.label == 'Effect volume');
    expect(volume.isEnabled(const Settings()), isTrue);
    expect(
      volume.isEnabled(const Settings(sound: SoundSettings(effects: false))),
      isFalse,
    );
  });

  test('library sources, local folders and launch config skip headings', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    final libraryIndex = kSettingsSchema.indexWhere(
      (c) => c.title == 'Library',
    );
    expect(navigation.selectCategory(libraryIndex), isTrue);
    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).row!.label, 'Automatic sources');
    final library = container.read(settingsNavProvider).category;
    final labels = <String>[];
    while (navigation.down()) {
      labels.add(container.read(settingsNavProvider).row!.label);
    }
    expect(labels, [
      'Refresh applications',
      'Game folders',
      'Scan folders again',
      'Game configuration',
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
        for (final cat in kSettingsSchema)
          for (final r in cat.rows) ...[r, ...r.subRows],
      ].firstWhere((r) => r.label == label);
      expect(row('Picture').editor, isNotNull);
      for (final label in [
        'Choose a picture…',
        'Connected controllers',
        'Game folders',
        'Game configuration',
        'Status bar',
        'Automatic sources',
        'Auto eco mode',
        'System information',
      ]) {
        expect(row(label).navigates, isTrue, reason: label);
      }
      const steamOff = Settings(sources: SourcesSettings(steam: false));
      expect(row('Close Steam after the game').isEnabled(steamOff), isFalse);
      expect(row('Tile order').description, isNotNull);
    },
  );

  test('every sidebar zone and section heading is translated', () {
    const french = AppStrings('fr');
    final headings = [
      for (final category in kSettingsSchema) ...[
        category.zone,
        for (final row in category.rows)
          if (row.isSectionHeading) row.label,
      ],
    ];
    expect(headings, isNotEmpty);
    const sameInFrench = {
      'Dock',
      'Sources',
      'FSR 4',
      'MAKO',
      'Interface',
      'VPN',
    };
    final untranslated = {
      for (final heading in headings)
        if (french.text(heading) == heading) heading,
    };
    expect(untranslated.difference(sameInFrench), isEmpty);
  });

  test('controller focus skips a row that enabledWhen turns off', () {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWithValue(
          const Settings(sound: SoundSettings(effects: false)),
        ),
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
        const Settings(sound: SoundSettings(effects: false)),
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

    // Home without desktop mode has 7 selectable rows: [1, 2, 3, 4, 6, 7, 9].
    final home = kSettingsSchema.indexWhere((c) => c.title == 'Home');
    expect(navigation.selectCategory(home), isTrue);

    // Ignored on the sidebar.
    expect(navigation.pageDown(), isFalse);
    expect(navigation.pageUp(), isFalse);

    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    expect(navigation.pageUp(), isFalse);

    // 5 selectable rows down skips heading 5 -> index 5 (row 7).
    expect(navigation.pageDown(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 7);

    // Another 5 clamps to last row (row 9).
    expect(navigation.pageDown(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 9);
    expect(navigation.pageDown(), isFalse);

    // 5 selectable rows up from row 9 lands on row 2.
    expect(navigation.pageUp(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 2);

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

  @override
  void openGameConfig({required CatalogApplication game}) {}

  @override
  void leaveGameConfig() {}
}

class _NoLearnInput extends ManualInputService {
  @override
  bool get canLearn => false;
}

class _FakeScreenPower implements ScreenPowerPort {
  @override
  bool get isSupported => true;

  @override
  Stream<void> get onResume => const Stream.empty();

  @override
  Future<void> setOn(ScreenPanel panel, {required bool on}) async {}

  @override
  Future<void> dispose() async {}
}

class _FakeBattery extends BatteryStatusNotifier {
  _FakeBattery(this.status);
  final BatteryStatus? status;

  @override
  BatteryStatus? build() => status;

  void set(BatteryStatus? next) => state = next;
}

class _FakeRumble extends UnsupportedRumble {
  bool available = true;

  @override
  bool isAvailable() => available;
}

final _padsProvider = NotifierProvider<_Pads, List<InputDeviceInfo>>(_Pads.new);

class _Pads extends Notifier<List<InputDeviceInfo>> {
  @override
  List<InputDeviceInfo> build() => const [
    InputDeviceInfo(eventPath: 'pad', name: 'Pad', isGamepad: true),
  ];

  void unplug() => state = const [];
}

class _FakeChargeLimit extends ChargeLimitNotifier {
  @override
  ChargeLimit build() => ChargeLimit.on;
}

class _FakeDesktopMode implements DesktopModePort {
  const _FakeDesktopMode({required this.available});

  final bool available;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> switchToDesktop() async {}
}
