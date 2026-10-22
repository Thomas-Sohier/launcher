// Order of the "All software" grid: the rules, the `all_software_sort` setting
// and L/R inside the grid, which pick the order instead of the section.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';
import 'package:toml/toml.dart';

CatalogApplication _app(
  String id,
  String title, {
  CatalogSource source = const CatalogSource(kind: CatalogSourceKind.local),
}) => CatalogApplicationAdapter(
  namespace: source.kind.name,
  sourceId: id,
  source: source,
  title: title,
  launchSpec: ApplicationLaunchSpec(executable: id),
);

List<String> _titles(Iterable<CatalogNode> nodes) => [
  for (final node in nodes) node.title,
];

/// Thirteen entries, one more than a row shows: the row ends on the "All
/// software" tile. Titles are out of alphabetical order on purpose.
const _titlesInConfig = [
  'Kodi',
  'écran',
  'Zelda',
  'Bluey',
  'Alto',
  'Emacs',
  'Mario',
  'Celeste',
  'Doom',
  'Hades',
  'Inside',
  'Journey',
  'Limbo',
];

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
          for (final title in _titlesInConfig)
            MenuEntry(id: title.toLowerCase(), title: title, exec: title),
        ],
      ),
      const MenuSection(
        name: 'Tools',
        entries: [MenuEntry(id: 'shell', title: 'Shell', exec: 'sh')],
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

void main() {
  group('order', () {
    final local = _app('b', 'beta');
    final game = _app(
      'a',
      'Alpha',
      source: const CatalogSource(
        kind: CatalogSourceKind.local,
        groupId: 'games',
      ),
    );
    final stream = _app(
      'h:1',
      'Aardvark',
      source: const CatalogSource(
        kind: CatalogSourceKind.moonlight,
        groupId: 'h',
      ),
    );
    final accented = _app('e', 'Écran');
    final apps = [stream, game, accented, local];

    test('recent keeps the launch order', () {
      expect(
        bySoftwareSort(apps, const ['local:e'], SoftwareSort.recent),
        byRecency(apps, const ['local:e']),
      );
    });

    test('title ignores case and accents', () {
      expect(_titles(bySoftwareSort(apps, const [], SoftwareSort.title)), [
        'Aardvark',
        'Alpha',
        'beta',
        'Écran',
      ]);
    });

    test('source groups local entries, then games, then each host', () {
      expect(_titles(bySoftwareSort(apps, const [], SoftwareSort.source)), [
        'beta',
        'Écran',
        'Alpha',
        'Aardvark',
      ]);
    });

    test('same titles keep the launch order', () {
      final twins = [_app('1', 'Doom'), _app('2', 'doom')];
      expect(bySoftwareSort(twins, const ['local:2'], SoftwareSort.title), [
        twins[1],
        twins[0],
      ]);
    });
  });

  group('config', () {
    test('all_software_sort parses, defaults and round-trips', () {
      Settings parse(String toml) =>
          LauncherConfig.fromMap(TomlDocument.parse(toml).toMap()).settings;

      expect(const Settings().allSoftwareSort, SoftwareSort.recent);
      expect(
        parse('[settings]\nall_software_sort = "title"').allSoftwareSort,
        SoftwareSort.title,
      );
      expect(
        parse('[settings]\nall_software_sort = "weird"').allSoftwareSort,
        SoftwareSort.recent,
      );
      const settings = Settings(allSoftwareSort: SoftwareSort.source);
      final reloaded = parse(
        TomlDocument.fromMap(
          LauncherConfig(settings: settings, sections: const []).toMap(),
        ).toString(),
      );
      expect(reloaded.allSoftwareSort, SoftwareSort.source);
    });
  });

  group('grid', () {
    Future<(ProviderContainer, _Config)> setUp(Settings settings) async {
      final input = ManualInputService();
      await input.start([]);
      final config = _Config(settings);
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => config),
          moonlightCatalogProvider.overrideWith((ref) async => const []),
          launchHistoryStoreProvider.overrideWithValue(
            MemoryLaunchHistoryStore(const ['local:zelda']),
          ),
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(null),
          swayWarningProvider.overrideWithValue(null),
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

    /// Opens the "All software" tile, last of the first row.
    void openAllSoftware(ProviderContainer container) {
      final shell = container.read(shellControllerProvider.notifier);
      for (var i = 0; i < Settings.defaultHomeRowLimit; i++) {
        shell.navigate(NavKey.right);
      }
      shell.navigate(NavKey.a);
      expect(
        container.read(focusProvider).currentFolder,
        isA<AllSoftwareFolder>(),
      );
    }

    test('the saved order applies to the grid, not to the rows', () async {
      final (container, _) = await setUp(
        const Settings(allSoftwareSort: SoftwareSort.title),
      );

      final row = container.read(sectionsProvider).first.entries;
      expect(row.first.title, 'Zelda');
      final all = row.last as AllSoftwareFolder;
      expect(all.sort, SoftwareSort.title);
      expect(_titles(all.children).take(4), [
        'Alto',
        'Bluey',
        'Celeste',
        'Doom',
      ]);
      expect(_titles(all.children).skip(4).take(2), ['écran', 'Emacs']);
    });

    test('R and L cycle the order and keep the cursor on its tile', () async {
      final (container, config) = await setUp(const Settings());
      final shell = container.read(shellControllerProvider.notifier);
      openAllSoftware(container);
      shell.navigate(NavKey.right); // Zelda → Kodi
      expect(container.read(focusProvider).selectedNode?.title, 'Kodi');

      shell.navigate(NavKey.r);
      await pumpEventQueue();
      expect(config.saved.last.allSoftwareSort, SoftwareSort.title);
      final focus = container.read(focusProvider);
      expect(focus.currentSection?.name, 'Apps');
      expect(_titles(focus.currentEntries).first, 'Alto');
      expect(focus.selectedNode?.title, 'Kodi');

      shell.navigate(NavKey.r);
      await pumpEventQueue();
      expect(config.saved.last.allSoftwareSort, SoftwareSort.source);

      shell.navigate(NavKey.r);
      await pumpEventQueue();
      expect(config.saved.last.allSoftwareSort, SoftwareSort.recent);

      shell.navigate(NavKey.l);
      await pumpEventQueue();
      expect(config.saved.last.allSoftwareSort, SoftwareSort.source);
      expect(container.read(focusProvider).currentSection?.name, 'Apps');
    });

    test('outside the grid, L/R still change the section', () async {
      final (container, config) = await setUp(const Settings());
      final shell = container.read(shellControllerProvider.notifier);

      shell.navigate(NavKey.r);

      expect(container.read(focusProvider).currentSection?.name, 'Tools');
      expect(config.saved, isEmpty);
    });
  });
}
