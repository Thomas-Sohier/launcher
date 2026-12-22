// Length of the home rows before the "All software" tile: `home_row_limit`,
// its bounds, and the Settings row set with the arrows.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:toml/toml.dart';

/// Records the persisted snapshots instead of touching config.toml.
class _Config extends ConfigNotifier {
  _Config(this.settings);

  final Settings settings;
  final saved = <Settings>[];

  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: settings,
    sections: [
      MenuSection(
        name: 'Apps',
        entries: [
          for (var i = 0; i < 30; i++)
            MenuEntry(id: 'app$i', title: 'App $i', exec: 'app$i'),
        ],
      ),
    ],
  );

  @override
  Future<void> saveSettings(Settings newSettings) async {
    saved.add(newSettings);
    state = AsyncData(
      LauncherConfig(
        settings: newSettings,
        sections: state.value?.sections ?? const [],
      ),
    );
  }
}

Future<(ProviderContainer, _Config)> _setUp(Settings settings) async {
  final input = ManualInputService();
  await input.start([]);
  final config = _Config(settings);
  final container = ProviderContainer(
    overrides: [
      configProvider.overrideWith(() => config),
      launchHistoryStoreProvider.overrideWithValue(MemoryLaunchHistoryStore()),
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(null),
      compositorWarningProvider.overrideWithValue(null),
    ],
  );
  addTearDown(() {
    container.dispose();
    input.dispose();
  });
  await container.read(configProvider.future);
  await container.read(launchHistoryProvider.future);
  return (container, config);
}

int _rowLength(ProviderContainer container) =>
    container.read(sectionsProvider).single.entries.length;

void main() {
  test('home_row_limit parses within 6..100, else 12', () {
    Settings parse(String value) => LauncherConfig.fromMap(
      TomlDocument.parse('[settings]\nhome_row_limit = $value').toMap(),
    ).settings;

    expect(const Settings().homeRowLimit, 12);
    expect(parse('30').homeRowLimit, 30);
    expect(parse('3').homeRowLimit, Settings.minHomeRowLimit);
    expect(parse('500').homeRowLimit, Settings.maxHomeRowLimit);
    expect(parse('"twenty"').homeRowLimit, Settings.defaultHomeRowLimit);
    final reloaded = LauncherConfig.fromMap(
      TomlDocument.parse(
        TomlDocument.fromMap(
          LauncherConfig(
            settings: const Settings(homeRowLimit: 42),
            sections: const [],
          ).toMap(),
        ).toString(),
      ).toMap(),
    );
    expect(reloaded.settings.homeRowLimit, 42);
  });

  test('grid_columns parses within 3..10, else 5, and round-trips', () {
    Settings parse(String value) => LauncherConfig.fromMap(
      TomlDocument.parse('[settings]\ngrid_columns = $value').toMap(),
    ).settings;

    expect(const Settings().gridColumns, 5);
    expect(parse('7').gridColumns, 7);
    expect(parse('1').gridColumns, Settings.minGridColumns);
    expect(parse('40').gridColumns, Settings.maxGridColumns);
    expect(parse('"five"').gridColumns, Settings.defaultGridColumns);
    final reloaded = LauncherConfig.fromMap(
      TomlDocument.parse(
        TomlDocument.fromMap(
          LauncherConfig(
            settings: const Settings(gridColumns: 8),
            sections: const [],
          ).toMap(),
        ).toString(),
      ).toMap(),
    );
    expect(reloaded.settings.gridColumns, 8);
  });

  test('a row is cut at the limit, plus the All software tile', () async {
    final (short, _) = await _setUp(const Settings(homeRowLimit: 6));
    expect(_rowLength(short), 7);
    expect(
      short.read(sectionsProvider).single.entries.last,
      isA<AllSoftwareFolder>(),
    );

    final (long, _) = await _setUp(const Settings(homeRowLimit: 30));
    expect(_rowLength(long), 30);
  });

  group('Settings row', () {
    /// Opens Settings › Home and selects "Tiles per row".
    Future<(ProviderContainer, _Config, void Function(NavKey))> open() async {
      final (container, config) = await _setUp(const Settings());
      final shell = container.read(shellControllerProvider.notifier);
      shell.openSettings();
      shell.navigate(NavKey.down); // Library
      shell.navigate(NavKey.down); // Applications
      shell.navigate(NavKey.down); // Graphics
      shell.navigate(NavKey.down); // Display
      shell.navigate(NavKey.down); // Home
      shell.navigate(NavKey.right); // first row
      for (var i = 0; i < 2; i++) {
        shell.navigate(NavKey.down);
      }
      expect(container.read(settingsNavProvider).row!.label, 'Tiles per row');
      return (container, config, shell.navigate);
    }

    int? editValue(ProviderContainer container) =>
        container.read(settingsNavProvider).editValue;

    test('A holds the focus, the arrows set the value, A saves it', () async {
      final (container, config, press) = await open();

      press(NavKey.a);
      expect(editValue(container), 12);
      press(NavKey.right);
      press(NavKey.right);
      press(NavKey.left);
      press(NavKey.right);
      expect(editValue(container), 14);
      // Up, down and the category keys stay on the row.
      press(NavKey.up);
      press(NavKey.down);
      expect(container.read(settingsNavProvider).row!.label, 'Tiles per row');
      press(NavKey.r);
      expect(editValue(container), 24);
      expect(container.read(settingsNavProvider).category.title, 'Home');
      expect(config.saved, isEmpty);

      press(NavKey.a);
      await pumpEventQueue();
      expect(editValue(container), isNull);
      expect(config.saved.single.homeRowLimit, 24);
      expect(_rowLength(container), 25);
    });

    test('the value stops at 6 and at 100', () async {
      final (container, config, press) = await open();

      press(NavKey.a);
      press(NavKey.l);
      expect(editValue(container), Settings.minHomeRowLimit);
      press(NavKey.left);
      expect(editValue(container), Settings.minHomeRowLimit);
      for (var i = 0; i < 12; i++) {
        press(NavKey.r);
      }
      press(NavKey.right);
      expect(editValue(container), Settings.maxHomeRowLimit);

      press(NavKey.a);
      await pumpEventQueue();
      expect(config.saved.single.homeRowLimit, Settings.maxHomeRowLimit);
    });

    test(
      'B puts the saved value back, an unchanged A writes nothing',
      () async {
        final (container, config, press) = await open();

        press(NavKey.a);
        press(NavKey.right);
        press(NavKey.b);
        await pumpEventQueue();
        expect(editValue(container), isNull);
        expect(container.read(settingsNavProvider).onContent, isTrue);
        expect(container.read(settingsProvider).homeRowLimit, 12);

        press(NavKey.a);
        press(NavKey.a);
        await pumpEventQueue();
        expect(config.saved, isEmpty);
      },
    );
  });

  test(
    'Interface size moves by 5 %, by 25 % with L/R, within 75-150 %',
    () async {
      final (container, config) = await _setUp(const Settings());
      final shell = container.read(shellControllerProvider.notifier);
      void press(NavKey key) => shell.navigate(key);
      int? editValue() => container.read(settingsNavProvider).editValue;
      shell.openSettings();
      press(NavKey.down); // Library
      press(NavKey.down); // Applications
      press(NavKey.down); // Graphics
      press(NavKey.down); // Display
      press(NavKey.right);
      press(NavKey.down);
      press(NavKey.down);
      expect(container.read(settingsNavProvider).row!.label, 'Interface size');

      press(NavKey.a);
      expect(editValue(), 100);
      press(NavKey.right);
      expect(editValue(), 105);
      press(NavKey.r);
      expect(editValue(), 130);
      press(NavKey.r);
      press(NavKey.r);
      expect(editValue(), 150);
      for (var i = 0; i < 4; i++) {
        press(NavKey.l);
      }
      expect(editValue(), 75);
      press(NavKey.right);
      press(NavKey.a);
      await pumpEventQueue();
      expect(config.saved.single.uiScale, .8);
    },
  );
}
