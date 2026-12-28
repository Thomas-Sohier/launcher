// Settings › Controllers and Power & display: what the machine lacks is dimmed
// with its reason, nothing shown is invented, and a tap does what A does.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/controllers/application/legion_go_battery_parser.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/application/settings_row_draft.dart';
import 'package:switch_launcher/src/features/settings/models/energy_help.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_container.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/pad_sensors_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/system_toggles_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

void main() {
  testWidgets('every row is drawn, in the cursor order', (tester) async {
    final world = await _World.open(tester);
    for (final title in ['Controllers', 'Power & display']) {
      world.select(title);
      await tester.pumpAndSettle();
      final category = kSettingsSchema.firstWhere((c) => c.title == title);
      expect(
        [
          for (final row in tester.widgetList<SettingsRow>(
            find.byType(SettingsRow),
          ))
            row.def!.label,
        ],
        [
          for (final index in category.selectableRowIndexesFor(
            world.settings,
            world.container.read(machineCapabilitiesProvider),
          ))
            category.rows[index].label,
        ],
        reason: title,
      );
    }
  });

  testWidgets('without a sensor or a system control, A plays the boundary', (
    tester,
  ) async {
    final world = await _World.open(tester);
    for (final (title, label) in [
      ('Controllers', 'Touchpad'),
      ('Controllers', 'Gyroscope'),
      ('Power & display', 'Native refresh rate'),
      ('Power & display', 'HDR'),
    ]) {
      world.select(title, label);
      await tester.pumpAndSettle();
      expect(find.textContaining('Not available'), findsWidgets);
      world.sounds.played.clear();
      world.press(NavKey.a);
      await tester.pumpAndSettle();
      expect(world.sounds.played, [SoundEffect.boundary], reason: label);
      expect(world.nav.activity, const Browsing(), reason: label);
    }
    expect(world.config.saved, isEmpty);
  });

  testWidgets('sensors and HDR flip the machine', (tester) async {
    final sensors = _Sensors();
    final toggles = _Toggles();
    final world = await _World.open(tester, sensors: sensors, toggles: toggles);
    world
      ..select('Controllers', 'Touchpad')
      ..press(NavKey.a);
    await tester.pumpAndSettle();
    expect(sensors.state.touchpad, isFalse);
    world
      ..select('Power & display', 'HDR')
      ..press(NavKey.a);
    await tester.pumpAndSettle();
    expect(toggles.hdr, isTrue);

    sensors.refuses = true;
    world
      ..select('Controllers', 'Gyroscope')
      ..press(NavKey.a);
    await tester.pumpAndSettle();
    expect(sensors.state.gyroscope, isFalse);
    expect(world.container.read(toastProvider)?.isError, isTrue);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the refresh rate works without opening the quick menu', (
    tester,
  ) async {
    final display = _Display();
    final world = await _World.open(tester, display: display);
    world.select('Power & display', 'Native refresh rate');
    await tester.pumpAndSettle();
    expect(find.text('144 Hz'), findsWidgets);
    world
      ..press(NavKey.a)
      ..press(NavKey.left)
      ..press(NavKey.a);
    await tester.pumpAndSettle();
    expect(display.rate, 60);
    expect(
      (await world.container.read(
        perfProfilesProvider.future,
      )).global.refreshRate,
      60,
    );

    display.refuses = true;
    world
      ..press(NavKey.a)
      ..press(NavKey.right)
      ..press(NavKey.a);
    await tester.pumpAndSettle();
    expect(display.rate, 60);
    expect(
      (await world.container.read(
        perfProfilesProvider.future,
      )).global.refreshRate,
      60,
    );
    expect(world.container.read(toastProvider)?.isError, isTrue);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a tap and A flip the eco mode, whose details come and go', (
    tester,
  ) async {
    final world = await _World.open(
      tester,
      settings: const Settings(
        energy: _screenStaysOn,
        eco: BatteryEcoSettings(enabled: false),
      ),
    );
    world.select('Power & display', 'Auto eco mode');
    await tester.pumpAndSettle();
    expect(find.text('Trigger threshold'), findsNothing);
    world.press(NavKey.a);
    await tester.pumpAndSettle();
    expect(world.settings.eco.enabled, isTrue);
    expect(find.text('Trigger threshold'), findsOneWidget);
    expect(world.nav.subPage, isNull);

    world.press(NavKey.down);
    expect(world.nav.row?.label, 'Eco threshold');
    final row = kSettingsSchema
        .firstWhere((c) => c.title == 'Power & display')
        .rows
        .firstWhere((r) => r.label == 'Auto eco mode');
    final index = kSettingsSchema
        .firstWhere((c) => c.title == 'Power & display')
        .rows
        .indexOf(row);
    world.container
        .read(shellControllerProvider.notifier)
        .touch(TouchItem(TouchArea.settingsRow, index));
    await tester.pumpAndSettle();
    expect(world.settings.eco.enabled, isFalse);
    expect(find.text('Trigger threshold'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('+ explains the row, and changes category elsewhere', (
    tester,
  ) async {
    final world = await _World.open(tester);
    world.select('Power & display', 'Battery TDP');
    await tester.pumpAndSettle();
    world.press(NavKey.plus);
    final help = world.container.read(modalProvider);
    expect(help, const HelpBubbleState('TDP on battery', batteryTdpHelp));
    world.press(NavKey.b);
    expect(world.container.read(modalProvider), isNull);
    expect(world.nav.row?.label, 'Battery TDP');

    world.select('Power & display', 'Low battery warning');
    world.press(NavKey.plus);
    expect(world.container.read(modalProvider), isNull);
    expect(world.nav.category.title, isNot('Power & display'));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('one choice sets everything that costs battery life', (
    tester,
  ) async {
    final world = await _World.open(tester);
    world.select('Power & display', 'Energy preset');
    await tester.pumpAndSettle();
    expect(find.text('Longest battery life'), findsWidgets);
    world.press(NavKey.a);
    while (world.nav.editValue! > 0) {
      world.press(NavKey.left);
    }
    if (world.nav.editValue! < 0) world.press(NavKey.right);
    world.press(NavKey.a);
    await tester.pumpAndSettle();
    expect(EnergyPreset.longest.matches(world.settings), isTrue);
    expect(world.settings.powerProfile.batteryTdpWatts, 8);
    expect(world.settings.powerProfile.acTdpWatts, 25);
    // No screen-off timer left behind.
    await world.config.saveSettings(
      world.settings.copyWith(energy: _screenStaysOn),
    );
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a dragged power is written once', (tester) async {
    final world = await _World.open(tester);
    world.select('Power & display', 'AC TDP');
    final row = world.nav.row!;
    final drafts = world.container.read(settingsRowDraftProvider.notifier);
    for (final watts in [24, 22, 20]) {
      drafts.put(row, watts);
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(world.config.saved, isEmpty);
    await tester.pumpAndSettle(SettingsRowDraftNotifier.fileDelay);
    expect(world.config.saved.single.powerProfile.acTdpWatts, 20);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('no controller: the card says so and invents nothing', (
    tester,
  ) async {
    final world = await _World.open(tester);
    world.select('Controllers');
    await tester.pumpAndSettle();
    expect(find.text('No controllers detected'), findsOneWidget);
    expect(find.text('0 active controllers'), findsOneWidget);
    expect(find.textContaining('Legion Go TrueStrike'), findsNothing);
    expect(find.textContaining(RegExp(r'^\w \d+ %')), findsNothing);
  });

  testWidgets('the detected controllers show their own charge', (tester) async {
    final world = await _World.open(
      tester,
      pads: const [
        InputDeviceInfo(
          eventPath: 'inputplumber:CompositeDevice0',
          name: 'Legion Go',
          isGamepad: true,
          origin: InputDeviceOrigin.builtin,
          virtualTarget: 'xb360',
        ),
      ],
      batteries: const [
        ControllerBattery(
          name: legionGoLeftControllerName,
          percent: 41,
          side: ControllerSide.left,
        ),
        ControllerBattery(
          name: legionGoRightControllerName,
          percent: 39,
          side: ControllerSide.right,
        ),
      ],
    );
    world.select('Controllers');
    await tester.pumpAndSettle();
    expect(find.text('L 41 % · R 39 %'), findsOneWidget);
    expect(find.text('1 active controller'), findsOneWidget);
  });

  testWidgets('the controllers page follows the cursor down a long list', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget page(int selected) => MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(1280, 720),
          disableAnimations: true,
        ),
        child: LauncherScope(
          theme: LauncherTheme(accent: Colors.cyan),
          strings: const AppStrings('en'),
          assetsRoot: '',
          child: ControllersPage(
            fixedStatus: const SettingsBarStatus(),
            devices: const [],
            selectedIndex: selected,
            bluetoothState: BluetoothReady(
              scanning: false,
              devices: [
                for (var i = 0; i < 20; i++)
                  BluetoothDevice(address: '$i', name: 'Device $i'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(page(0));
    await tester.pumpAndSettle();
    final last = find.text('Device 19');
    expect(tester.getCenter(last).dy, greaterThan(720));
    await tester.pumpWidget(page(20));
    await tester.pumpAndSettle();
    expect(tester.getCenter(last).dy, lessThan(720 - 40));
    await tester.pumpWidget(page(0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Device 0')).dy, lessThan(300));
  });
}

/// No idle timer behind the page.
const _screenStaysOn = EnergySettings(screenOffMinutes: 0);

class _World {
  _World._(this.container, this.config, this.sounds);

  static Future<_World> open(
    WidgetTester tester, {
    Settings settings = const Settings(energy: _screenStaysOn),
    PadSensorsPort sensors = const UnsupportedPadSensors(),
    SystemTogglesPort toggles = const _NoToggles(),
    DisplayPerfPort? display,
    List<InputDeviceInfo> pads = const [],
    List<ControllerBattery> batteries = const [],
  }) async {
    tester.view
      ..physicalSize = const Size(1920, 3600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final config = _Config(settings);
    final sounds = _Sounds();
    final container = ProviderContainer(
      overrides: [
        assetsRootProvider.overrideWithValue('/unused'),
        configProvider.overrideWith(() => config),
        soundEffectsProvider.overrideWithValue(sounds),
        screenPowerPortProvider.overrideWithValue(_Screen()),
        batteryStatusProvider.overrideWith(_Battery.new),
        padSensorsPortProvider.overrideWithValue(sensors),
        padSensorsStoreProvider.overrideWithValue(_SensorsStore()),
        systemTogglesPortProvider.overrideWithValue(toggles),
        displayPerfPortProvider.overrideWithValue(
          display ?? const UnsupportedDisplayPerf(),
        ),
        perfProfileStoreProvider.overrideWithValue(MemoryPerfProfileStore()),
        connectedGamepadsProvider.overrideWithValue(pads),
        unmatchedControllerBatteriesProvider.overrideWithValue(batteries),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    container.read(shellControllerProvider.notifier).openSettings();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsContainer()),
      ),
    );
    await tester.pumpAndSettle();
    return _World._(container, config, sounds);
  }

  final ProviderContainer container;
  final _Config config;
  final _Sounds sounds;

  SettingsNavState get nav => container.read(settingsNavProvider);
  Settings get settings => container.read(settingsProvider);

  void press(NavKey key) =>
      container.read(shellControllerProvider.notifier).navigate(key);

  void select(String category, [String? label]) {
    final index = kSettingsSchema.indexWhere((c) => c.title == category);
    final notifier = container.read(settingsNavProvider.notifier)
      ..selectCategory(index)
      ..intoContent();
    if (label == null) return;
    notifier.selectRow(
      kSettingsSchema[index].rows.indexWhere((r) => r.label == label),
    );
    expect(nav.row?.label, label);
  }
}

class _Config extends ConfigNotifier {
  _Config(this.initial);

  final Settings initial;
  final saved = <Settings>[];

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: initial, sections: const []);

  @override
  Future<void> saveSettings(Settings settings) async {
    saved.add(settings);
    state = AsyncData(LauncherConfig(settings: settings, sections: const []));
  }
}

class _Sounds extends SoundEffects {
  final played = <SoundEffect>[];

  @override
  void play(SoundEffect effect) => played.add(effect);
}

class _Screen implements ScreenPowerPort {
  @override
  bool get isSupported => true;
  @override
  Stream<void> get onResume => const Stream.empty();
  @override
  Future<void> setOn(ScreenPanel panel, {required bool on}) async {}
  @override
  Future<void> dispose() async {}
}

class _Battery extends BatteryStatusNotifier {
  @override
  BatteryStatus? build() => const BatteryStatus(percent: 60);
}

class _Sensors implements PadSensorsPort {
  PadSensors state = const PadSensors(touchpad: true, gyroscope: false);
  bool refuses = false;

  @override
  Future<PadSensors> read() async => state;

  @override
  Future<void> set(PadSensor sensor, {required bool on}) async {
    if (refuses) {
      throw PadSensorsException(sensor, 'The gyroscope could not be switched');
    }
    state = state.having(sensor, on: on);
  }

  @override
  Stream<void> get resets => const Stream.empty();
  @override
  Future<void> dispose() async {}
}

class _SensorsStore implements PadSensorsStore {
  PadSensors _kept = PadSensors.unavailable;

  @override
  Future<PadSensors> read() async => _kept;
  @override
  Future<void> write(PadSensors sensors) async => _kept = sensors;
}

class _NoToggles implements SystemTogglesPort {
  const _NoToggles();

  @override
  Future<SystemToggleState> read(SystemToggle toggle) async =>
      const ToggleUnavailable();
  @override
  Future<void> write(SystemToggle toggle, {required bool on}) async {}
}

class _Toggles implements SystemTogglesPort {
  bool hdr = false;

  @override
  Future<SystemToggleState> read(SystemToggle toggle) async =>
      toggle == SystemToggle.hdr
      ? ToggleReady(on: hdr)
      : const ToggleUnavailable();
  @override
  Future<void> write(SystemToggle toggle, {required bool on}) async => hdr = on;
}

class _Display extends UnsupportedDisplayPerf {
  int rate = 144;
  bool refuses = false;

  @override
  Future<DisplayPerfState> read() async =>
      DisplayPerfState(refreshRate: rate, screenRates: const [144, 60]);

  @override
  Future<void> setRefreshRate(int hz) async {
    if (refuses) {
      throw const DisplayPerfException(
        DisplayPerfSetting.refreshRate,
        'Refused',
      );
    }
    rate = hz;
  }
}
