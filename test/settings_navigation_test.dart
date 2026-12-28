import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/page_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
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

    // Profile: headings (0, 2, 4) are skipped.
    final labels = <String>[];
    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    do {
      labels.add(container.read(settingsNavProvider).row!.label);
    } while (navigation.down());
    expect(labels, [
      'Activity statistics',
      'Local playtime tracking',
      'Name',
      'Picture',
      'Choose a picture…',
    ]);
    expect(container.read(settingsNavProvider).rowIndex, 7);

    // Controllers: Devices heading (0), Connected controllers (1), Virtual
    // profile heading (2), Virtual controller (3), Guide (4), Touchpad (5),
    // Gyroscope (6), Feedback & lighting heading (7), Vibration (8), Joystick
    // LEDs (9).
    final controllers = kSettingsSchema.firstWhere(
      (cat) => cat.title == 'Controllers',
    );
    expect(controllers.rows[1].action, SettingsRowAction.openControllers);
    expect(controllers.selectableRowIndexesFor(const Settings()), [1, 4, 5, 6]);
    expect(
      controllers.selectableRowIndexesFor(
        const Settings(),
        const MachineCapabilities(hasControllerProfile: true),
      ),
      [1, 3, 4, 5, 6],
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
      [1, 3, 4, 5, 6, 8, 9],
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
    final screenHeading = power.rows.indexWhere(
      (r) => r.label == 'Built-in display and dock',
    );
    final batteryHeading = power.rows.indexWhere((r) => r.label == 'Battery');
    expect(
      isRowVisibleInList(
        power.rows,
        screenHeading,
        const MachineCapabilities(),
      ),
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
        screenHeading,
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
        screenHeading,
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
    expect(container.read(settingsNavProvider).row!.label, 'Energy preset');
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
      expect(nav.row!.label, 'Screen off');
    });

    test('also while only browsing', () async {
      final nav = await loseBattery(machine(blanking: true), editing: false);

      expect(nav.category.title, 'Power & display');
      expect(nav.row!.label, 'Screen off');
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
      final rumbleSub = container.listen(rumbleAvailableProvider, (_, _) {});
      addTearDown(rumbleSub.close);
      await container.read(rumbleAvailableProvider.future);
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
      await container.read(rumbleAvailableProvider.future);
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
      [1, 5, 6],
    );
    expect(
      controllers.selectableRowIndexesFor(
        const Settings(),
        const MachineCapabilities(
          canLearnGuide: false,
          hasControllerProfile: true,
        ),
      ),
      [1, 3, 5, 6],
    );
    expect(controllers.selectableRowIndexesFor(const Settings()), [1, 4, 5, 6]);

    final container = ProviderContainer(
      overrides: [inputServiceProvider.overrideWithValue(_NoLearnInput())],
    );
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);
    expect(navigation.selectCategory(controllersIndex), isTrue);
    expect(navigation.intoContent(), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    // Straight to the sensors: the Guide row is skipped.
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).row!.label, 'Touchpad');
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
    expect(container.read(settingsNavProvider).row!.label, 'Update channel');
    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).row!.label, 'Software update');
    expect(
      container.read(settingsNavProvider).row!.action,
      SettingsRowAction.checkOrInstallUpdate,
    );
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

  test('generic sub-menu supports A open, move inside, and B return', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final settingsRef = container.read(_testRefProvider);
    final input = SettingsInput(settingsRef, _NoopRoutes());
    final navigation = container.read(settingsNavProvider.notifier);

    final categoryIndex = kSettingsSchema.indexWhere(
      (c) => c.rows.any((r) => r.label == 'System information'),
    );
    final menuIndex = kSettingsSchema[categoryIndex].rows.indexWhere(
      (r) => r.label == 'System information',
    );
    navigation
      ..selectCategory(categoryIndex)
      ..intoContent()
      ..selectRow(menuIndex);

    input.handle(NavKey.a);
    final inside = container.read(settingsNavProvider);
    expect(inside.subPage, SubMenuSubPage(menuIndex));
    final first = inside.row!.label;

    expect(navigation.down(), isTrue);
    expect(container.read(settingsNavProvider).row!.label, isNot(first));
    input.handle(NavKey.b);
    expect(container.read(settingsNavProvider).subPage, isNull);
    expect(container.read(settingsNavProvider).rowIndex, menuIndex);
  });

  test('a choice of the status bar is edited in place, B cancels', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final input = SettingsInput(
      container.read(_testRefProvider),
      _NoopRoutes(),
    );
    final homeIndex = kSettingsSchema.indexWhere((c) => c.title == 'Home');
    container.read(settingsNavProvider.notifier)
      ..selectCategory(homeIndex)
      ..intoContent()
      ..selectRow(
        kSettingsSchema[homeIndex].rows.indexWhere(
          (r) => r.label == 'Clock in the status bar',
        ),
      );
    input.handle(NavKey.a);
    expect(container.read(settingsNavProvider).editValue, 0);
    input.handle(NavKey.right);
    expect(container.read(settingsNavProvider).editValue, 1);
    input.handle(NavKey.b);
    expect(container.read(settingsNavProvider).editValue, isNull);
  });

  test('the Auto eco summary formats cleanly', () {
    final view = SettingsView(
      guideBinding: Binding.guideButton(),
      gamepadCount: 1,
    );
    const en = AppStrings('en');

    expect(
      autoEcoSummary(
        view,
        const Settings(eco: BatteryEcoSettings(enabled: false)),
        en,
      ),
      'Turned off',
    );
    expect(autoEcoSummary(view, const Settings(), en), '≤ 30 % → 8 W · 30 FPS');
    expect(
      autoEcoSummary(
        view,
        const Settings(
          eco: BatteryEcoSettings(
            thresholdPercent: 20,
            tdpWatts: 12,
            fpsLimit: 40,
          ),
        ),
        en,
      ),
      '≤ 20 % → 12 W · 40 FPS',
    );
  });

  test('appearance holds accent, readability and screen', () {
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
        'System accent colour',
        'Accent colour',
        'Readability and behaviour',
        'Interface size',
        'Interface animations',
        'Complete quick menu by default',
        'Screen',
        'Brightness',
        'Night light',
      ],
    );
    final shown = container
        .read(settingsNavProvider)
        .category
        .selectableRowIndexesFor(const Settings());
    expect(shown, [1, 3, 4, 5, 7, 8]);
    for (var row = 1; row < shown.length; row++) {
      expect(navigation.down(), isTrue);
      expect(container.read(settingsNavProvider).rowIndex, shown[row]);
    }
    expect(navigation.down(), isFalse);
  });

  test('power & display holds screen, battery, profile and eco rows', () {
    final power = kSettingsSchema.firstWhere(
      (c) => c.title == 'Power & display',
    );
    List<String> selectable(
      MachineCapabilities machine, [
      Settings? settings,
    ]) => [
      for (final index in power.selectableRowIndexesFor(
        settings ?? const Settings(),
        machine,
      ))
        power.rows[index].label,
    ];
    const everywhere = [
      'Controller low battery warning',
      'Performance profiles',
      'Sleep timer',
      'Overscan calibration',
    ];
    const console = MachineCapabilities(
      screenBlanking: true,
      chargeLimit: true,
      hasBattery: true,
    );
    const screen = [
      'Native refresh rate',
      'HDR',
      'Smart dock mode',
      'Screen off',
    ];
    const battery = [
      'Auto sleep',
      'Charge limit',
      'Low battery warning',
      'Controller low battery warning',
      'AC / Battery profile',
    ];
    const sourceDetails = [
      'AC TDP',
      'AC refresh rate',
      'Battery TDP',
      'Battery refresh rate',
    ];
    expect(selectable(const MachineCapabilities()), everywhere);
    expect(
      selectable(
        const MachineCapabilities(screenBlanking: true, chargeLimit: true),
      ),
      [...screen, 'Charge limit', ...everywhere],
    );
    const eco = [
      'Auto eco mode',
      'Eco threshold',
      'Eco TDP',
      'Eco FPS limit',
      'Eco brightness',
    ];
    expect(selectable(console), [
      'Energy preset',
      ...screen,
      ...battery,
      ...sourceDetails,
      ...eco,
      'Performance profiles',
      'Sleep timer',
      'Overscan calibration',
    ]);
    // The details of a switch come and go with it.
    expect(
      selectable(
        console,
        const Settings(powerProfile: PowerProfileSettings(enabled: false)),
      ),
      [
        'Energy preset',
        ...screen,
        ...battery,
        ...eco,
        'Performance profiles',
        'Sleep timer',
        'Overscan calibration',
      ],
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
      (9, 'Clock in the status bar'),
      (10, 'Show date'),
      (11, 'Show console battery'),
      (12, 'Show TrueStrike controller battery'),
      (13, 'Show the network'),
      (14, 'Desktop mode button in the dock'),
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
      (r) => r.label == 'Desktop mode button in the dock',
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
    expect(container.read(settingsNavProvider).row!.label, 'Steam library');
    final library = container.read(settingsNavProvider).category;
    final labels = <String>[];
    while (navigation.down()) {
      labels.add(container.read(settingsNavProvider).row!.label);
    }
    expect(labels, [
      'Flatpak applications',
      'Emulation & ROMs',
      'Desktop entries (.desktop)',
      'Game folders',
      'Add a game folder…',
      'Windows executable runner (.exe)',
      'Close Steam after exiting a game',
      'Refresh the catalogue',
      'Global game configuration',
    ]);
    final commands = {
      for (final row in library.rows)
        if (row.isCommand) row.action,
    };
    expect(commands, {SettingsRowAction.rescanLibrary});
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
        'Add a game folder…',
        'Global game configuration',
        'Performance profiles',
        'System information',
      ]) {
        expect(row(label).navigates, isTrue, reason: label);
      }
      const steamOff = Settings(sources: SourcesSettings(steam: false));
      expect(
        row('Close Steam after exiting a game').isEnabled(steamOff),
        isFalse,
      );
      expect(row('Tile order').description, isNotNull);
    },
  );

  test('every sidebar zone and section heading is translated', () {
    const french = AppStrings('fr');
    final headings = [
      for (final category in kSettingsSchema) ...[
        category.zone,
        for (final row in category.rows)
          if (row.isSectionHeading && row.displayLabel.isNotEmpty)
            row.displayLabel,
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
    while (navigation.down()) {
      expect(container.read(settingsNavProvider).rowIndex, isNot(volume));
    }
    expect(navigation.selectRow(volume), isFalse);
  });

  test('pageUp and pageDown jump selectable rows and clamp at ends', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final navigation = container.read(settingsNavProvider.notifier);

    // Home without desktop mode has 11 selectable rows:
    // [1, 2, 3, 4, 6, 7, 9, 10, 11, 12, 13].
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

    // Another 8 clamps to the last row (row 13).
    expect(navigation.pageDown(8), isTrue);
    expect(container.read(settingsNavProvider).rowIndex, 13);
    expect(navigation.pageDown(), isFalse);

    // 5 selectable rows up skips heading 8 -> row 7.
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

  @override
  void openGameConfig({required CatalogApplication game}) {}

  @override
  void expandGameConfig() {}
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
  Future<bool> isAvailable() async => available;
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
