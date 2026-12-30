// Settings rows drawn from the schema: same order for the eye and the cursor,
// dimmed rows, values the machine keeps, writes that wait for the finger.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_source_of.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/application/settings_row_draft.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_container.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/system_toggles_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

void main() {
  RowDef row(String label) => [
    for (final category in kSettingsSchema) ...category.rows,
  ].firstWhere((r) => r.label == label && !r.isSectionHeading);

  testWidgets('each category shows the schema rows, in the cursor order', (
    tester,
  ) async {
    final world = await _World.open(tester);
    for (final title in ['Profile', 'Appearance', 'Home', 'Audio', 'Library']) {
      world.select(title);
      await tester.pumpAndSettle();
      final drawn = tester
          .widgetList<SettingsRow>(find.byType(SettingsRow))
          .map((w) => w.def!.label)
          .toList();
      final category = kSettingsSchema.firstWhere((c) => c.title == title);
      expect(drawn, [
        for (final index in category.selectableRowIndexesFor(const Settings()))
          category.rows[index].label,
      ], reason: title);
    }
  });

  testWidgets('A on a dimmed row only plays the boundary sound', (
    tester,
  ) async {
    final world = await _World.open(tester);
    for (final label in ['Touchpad', 'Gyroscope']) {
      world.select(
        kSettingsSchema.firstWhere((c) => c.rows.contains(row(label))).title,
        label,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is SettingsRow && w.def == row(label),
          ),
          matching: find.textContaining('Not available'),
        ),
        findsOneWidget,
      );
      world.sounds.played.clear();
      world.press(NavKey.a);
      await tester.pumpAndSettle();
      expect(world.sounds.played, [SoundEffect.boundary]);
      expect(world.nav.activity, const Browsing());
    }
    expect(world.config.saved, isEmpty);
  });

  testWidgets('the volume follows the arrows, and B restores it', (
    tester,
  ) async {
    final world = await _World.open(tester);
    world
      ..select('Audio', 'Master volume')
      ..press(NavKey.a);
    expect(world.nav.editValue, 50);
    world.press(NavKey.right);
    await tester.pumpAndSettle();
    expect(world.quick.volumes, [.55]);
    expect(find.text('55 %'), findsOneWidget);
    world.press(NavKey.b);
    await tester.pumpAndSettle();
    expect(world.quick.volumes, [.55, .5]);
    expect(find.text('50 %'), findsOneWidget);
    expect(world.config.saved, isEmpty);
  });

  testWidgets('a dragged brightness writes the last value, once per pause', (
    tester,
  ) async {
    final world = await _World.open(tester);
    world.select('Appearance', 'Brightness');
    await tester.pumpAndSettle();
    final drafts = world.container.read(settingsRowDraftProvider.notifier);
    for (final value in [60, 65, 70]) {
      drafts.put(row('Brightness'), value);
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(world.quick.brightnesses, isEmpty);
    expect(find.text('70 %'), findsOneWidget);
    await tester.pumpAndSettle(SettingsRowDraftNotifier.machineDelay);
    expect(world.quick.brightnesses, [.7]);
    expect(world.container.read(settingsRowDraftProvider), isNull);
  });

  testWidgets('a refused level goes back and says so', (tester) async {
    final world = await _World.open(tester);
    world.quick.refuses = true;
    world.select('Audio', 'Master volume');
    world.container
        .read(settingsRowDraftProvider.notifier)
        .put(row('Master volume'), 80);
    await tester.pump(SettingsRowDraftNotifier.machineDelay);
    await tester.pump();
    await tester.pump();
    expect(
      world.container.read(toastProvider)?.message,
      startsWith('Could not change the setting'),
    );
    expect(find.text('50 %'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the audio output is a choice shared by A and the finger', (
    tester,
  ) async {
    final world = await _World.open(tester);
    world.select('Audio', 'Output device');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Headset'));
    await tester.pumpAndSettle();
    expect(world.audio.current, 'b');
    world
      ..press(NavKey.a)
      ..press(NavKey.left)
      ..press(NavKey.a);
    await tester.pumpAndSettle();
    expect(world.audio.current, 'a');
  });

  testWidgets('night light and microphone flip the shared switches', (
    tester,
  ) async {
    final world = await _World.open(tester);
    world
      ..select('Appearance', 'Night light')
      ..press(NavKey.a);
    await tester.pumpAndSettle();
    expect(world.toggles.on[SystemToggle.nightMode], isTrue);
    final mute = row('Mute microphone');
    SettingsView view() => world.container.read(settingsViewProvider);
    expect(mute.switchState(view(), const Settings()), isFalse);
    world
      ..select('Audio', 'Mute microphone')
      ..press(NavKey.a);
    await tester.pumpAndSettle();
    expect(world.toggles.on[SystemToggle.microphone], isFalse);
    expect(mute.switchState(view(), const Settings()), isTrue);
  });

  testWidgets('a tile shape and an accent of the file stay as they are', (
    tester,
  ) async {
    const old = Color(0xFFE60012);
    final world = await _World.open(
      tester,
      const Settings(
        accent: old,
        home: HomeSettings(tileAspectRatio: 3 / 2),
      ),
    );
    world.select('Home', 'Tile shape');
    await tester.pumpAndSettle();
    // Both the header value readout and the selected custom segment show '3:2'.
    expect(find.text('3:2'), findsNWidgets(2));
    await tester.tap(find.text('Portrait'));
    await tester.pumpAndSettle();
    expect(world.config.saved.single.home.tileAspectRatio, 3 / 4);
    expect(find.text('3:2'), findsNothing);

    world.select('Appearance', 'Accent colour');
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsOneWidget);
    expect(world.config.saved.last.accent, old);
    await tester.tap(find.text('Emerald'));
    await tester.pumpAndSettle();
    expect(world.config.saved.last.accent, isNot(old));
    expect(find.text('Custom'), findsNothing);
    await tester.pump(const Duration(seconds: 10)); // the toast leaves
  });

  test('the reset only touches the interface', () {
    const home = HomeSettings(
      favoriteEntries: ['steam:1'],
      hiddenEntryIds: {'steam:2'},
      rowLimit: 24,
    );
    const settings = Settings(
      language: 'fr',
      accent: Color(0xFFE60012),
      uiScale: 1.5,
      trackPlayTime: false,
      home: home,
      user: UserSettings(name: 'Alex', avatar: 'photos/me.png'),
      sources: SourcesSettings(gameFolders: ['/games'], steam: false),
      energy: EnergySettings(screenOffMinutes: 7),
      sound: SoundSettings(effects: false, device: 'hw:1'),
    );
    final reset = SettingsActions.interfaceDefaults(settings);
    const defaults = Settings();
    expect(reset.accent, defaults.accent);
    expect(reset.uiScale, defaults.uiScale);
    expect(reset.home.rowLimit, defaults.home.rowLimit);
    expect(reset.sound.effects, defaults.sound.effects);

    expect(reset.language, 'fr');
    expect(reset.user, settings.user);
    expect(reset.sources, settings.sources);
    expect(reset.energy, settings.energy);
    expect(reset.trackPlayTime, isFalse);
    expect(reset.sound.device, 'hw:1');
    expect(reset.home.favoriteEntries, home.favoriteEntries);
    expect(reset.home.hiddenEntryIds, home.hiddenEntryIds);
  });

  test('the source of a played title comes from its identifier', () {
    expect(catalogSourceOf('steam:42')?.label, 'Steam');
    expect(catalogSourceOf('emulation:snes')?.name, 'emulation');
    expect(catalogSourceOf('games:/x.exe')?.name, 'pcGame');
    expect(catalogSourceOf('local:kodi')?.name, 'manual');
    expect(catalogSourceOf('unknown:1'), isNull);
    expect(catalogSourceOf('kodi'), isNull);
  });

  test('every accent offered has a legible ink', () {
    for (final choice in settingsAccentChoices) {
      final colors = LauncherTheme(accent: choice.color).at(1).colors;
      final a = colors.onAccent.computeLuminance();
      final b = choice.color.computeLuminance();
      final (hi, lo) = a > b ? (a, b) : (b, a);
      expect((hi + .05) / (lo + .05), greaterThan(4.5), reason: choice.label);
    }
  });
}

/// The Settings page over a fake machine.
class _World {
  _World._(this.container, this.config, this.quick, this.audio, this.toggles);

  static Future<_World> open(
    WidgetTester tester, [
    Settings settings = const Settings(),
  ]) async {
    tester.view
      ..physicalSize = const Size(1920, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final config = _Config(settings);
    final quick = _Quick();
    final audio = _Audio();
    final toggles = _Toggles();
    final sounds = _Sounds();
    final container = ProviderContainer(
      overrides: [
        assetsRootProvider.overrideWithValue('/unused'),
        configProvider.overrideWith(() => config),
        quickSettingsPortProvider.overrideWithValue(quick),
        audioRoutePortProvider.overrideWithValue(audio),
        systemTogglesPortProvider.overrideWithValue(toggles),
        soundEffectsProvider.overrideWithValue(sounds),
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
    return _World._(container, config, quick, audio, toggles)..sounds = sounds;
  }

  final ProviderContainer container;
  final _Config config;
  final _Quick quick;
  final _Audio audio;
  final _Toggles toggles;
  late final _Sounds sounds;

  SettingsNavState get nav => container.read(settingsNavProvider);

  void press(NavKey key) =>
      container.read(shellControllerProvider.notifier).navigate(key);

  void select(String category, [String? label]) {
    final index = kSettingsSchema.indexWhere((c) => c.title == category);
    final notifier = container.read(settingsNavProvider.notifier)
      ..selectCategory(index)
      ..intoContent();
    if (label != null) {
      notifier.selectRow(
        kSettingsSchema[index].rows.indexWhere(
          (r) => r.label == label && !r.isSectionHeading,
        ),
      );
      expect(nav.row?.label, label);
    }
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

class _Quick extends UnsupportedQuickSettings {
  double brightness = .5;
  double volume = .5;
  bool refuses = false;
  final brightnesses = <double>[];
  final volumes = <double>[];

  @override
  Future<QuickSettings> read() async =>
      QuickSettings(brightness: brightness, volume: volume);

  @override
  Future<void> setBrightness(double value) async =>
      brightnesses.add(brightness = value);

  @override
  Future<void> setVolume(double value) async {
    if (refuses) {
      throw const QuickSettingsException(QuickSetting.volume, 'Refused');
    }
    volumes.add(volume = value);
  }
}

class _Audio implements AudioRoutePort {
  String current = 'a';

  @override
  Future<List<AudioRoute>> listRoutes() async => [
    for (final (id, name) in [('a', 'Speakers'), ('b', 'Headset')])
      AudioRoute(id: id, name: name, isDefault: id == current),
  ];

  @override
  Future<void> setDefault(String id) async => current = id;
}

class _Toggles implements SystemTogglesPort {
  final on = {SystemToggle.nightMode: false, SystemToggle.microphone: true};

  @override
  Future<SystemToggleState> read(SystemToggle toggle) async =>
      switch (on[toggle]) {
        final value? => ToggleReady(on: value),
        null => const ToggleUnavailable(),
      };

  @override
  Future<void> write(SystemToggle toggle, {required bool on}) async =>
      this.on[toggle] = on;
}

class _Sounds extends SoundEffects {
  final played = <SoundEffect>[];

  @override
  void play(SoundEffect effect) => played.add(effect);
}
