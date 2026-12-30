// Favourites (Y on a home tile): persistence, the dedicated row the catalogue
// builds from `favorite_entries`, and the input routing.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/presentation/home_container.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:toml/toml.dart';

/// Records the persisted snapshots instead of touching config.toml.
class _Config extends ConfigNotifier {
  _Config({this.settings = const Settings()});

  final Settings settings;
  final saved = <LauncherConfig>[];

  static const _sections = [
    MenuSection(
      name: 'Apps',
      entries: [
        MenuEntry(id: 'one', title: 'One', exec: 'one'),
        MenuEntry(id: 'two', title: 'Two', exec: 'two'),
      ],
    ),
    MenuSection(
      name: 'Games',
      entries: [MenuEntry(id: 'three', title: 'Three', exec: 'three')],
    ),
  ];

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: settings, sections: _sections);

  @override
  Future<void> saveSettings(Settings newSettings) async {
    final next = state.value!.withSettings(newSettings);
    saved.add(next);
    state = AsyncData(next);
  }
}

ProviderContainer _container(_Config config) {
  final container = ProviderContainer(
    overrides: [configProvider.overrideWith(() => config)],
  );
  addTearDown(container.dispose);
  return container;
}

/// Ids of each row after the leading "All" row (checked on its own below).
List<List<String>> _sectionIds(ProviderContainer container) {
  final sections = container.read(sectionsProvider);
  expect(sections.first.name, 'All');
  return [
    for (final section in sections.skip(1))
      [for (final node in section.entries) node.id],
  ];
}

void main() {
  group('config', () {
    test('favourites parse from TOML in the order they were pinned', () {
      final config = LauncherConfig.fromMap(
        TomlDocument.parse('''
[settings]
favorite_entries = ["local:two", "other:host:3"]
''').toMap(),
      );
      expect(config.settings.home.favoriteEntries, [
        'local:two',
        'other:host:3',
      ]);
      expect(const Settings().home.favoriteEntries, isEmpty);
    });

    test('favourites survive a TOML round-trip, order included', () {
      const settings = Settings(
        home: HomeSettings(favoriteEntries: ['local:three', 'local:one']),
      );
      final reloaded = LauncherConfig.fromMap(
        TomlDocument.parse(
          TomlDocument.fromMap(
            LauncherConfig(settings: settings, sections: const []).toMap(),
          ).toString(),
        ).toMap(),
      );
      expect(reloaded.settings.home.favoriteEntries, [
        'local:three',
        'local:one',
      ]);
    });
  });

  group('catalogue', () {
    test('default homeFilters=false shows a single unified All row', () async {
      final container = _container(_Config());
      await container.read(configProvider.future);

      final sections = container.read(sectionsProvider);
      expect(sections.map((section) => section.name), ['All']);
      expect(sections.single.entries.map((node) => node.id), [
        'local:one',
        'local:two',
        'local:three',
      ]);
    });

    test(
      'default homeFilters=false still shows favorites row when pinned',
      () async {
        final container = _container(
          _Config(
            settings: const Settings(
              home: HomeSettings(favoriteEntries: ['local:three']),
            ),
          ),
        );
        await container.read(configProvider.future);

        final sections = container.read(sectionsProvider);
        expect(sections.map((section) => section.name), ['Favorites', 'All']);
        expect(sections.first.entries.map((node) => node.id), ['local:three']);
        expect(sections.last.entries.map((node) => node.id), [
          'local:one',
          'local:two',
          'local:three',
        ]);
      },
    );

    test('a favourites row comes first, in pinned order', () async {
      final container = _container(
        _Config(
          settings: const Settings(
            home: HomeSettings(
              filters: true,
              favoriteEntries: ['local:three', 'local:one'],
            ),
          ),
        ),
      );
      await container.read(configProvider.future);

      final ids = _sectionIds(container);
      // Order of the pinned list, not of the sections.
      expect(ids.first, ['local:three', 'local:one']);
      expect(ids.skip(1), [
        ['local:one', 'local:two'],
        ['local:three'],
      ]);
    });

    test('"All" leads the rows, with every application', () async {
      final container = _container(
        _Config(
          settings: const Settings(
            home: HomeSettings(filters: true, favoriteEntries: ['local:three']),
          ),
        ),
      );
      await container.read(configProvider.future);

      final sections = container.read(sectionsProvider);
      expect(sections.map((section) => section.name), [
        'All',
        'Favorites',
        'Apps',
        'Games',
      ]);
      expect(sections.first.entries.map((node) => node.id), [
        'local:one',
        'local:two',
        'local:three',
      ]);
    });

    test('nothing pinned, nothing added', () async {
      final container = _container(
        _Config(settings: const Settings(home: HomeSettings(filters: true))),
      );
      await container.read(configProvider.future);

      expect(_sectionIds(container), [
        ['local:one', 'local:two'],
        ['local:three'],
      ]);
    });

    test('stale and hidden ids leave no hole in the row', () async {
      final container = _container(
        _Config(
          settings: const Settings(
            home: HomeSettings(
              filters: true,
              favoriteEntries: ['local:gone', 'local:two', 'local:one'],
              hiddenEntryIds: {'local:two'},
            ),
          ),
        ),
      );
      await container.read(configProvider.future);

      expect(_sectionIds(container).first, ['local:one']);
    });

    test('the row sits above the folders, not inside them', () async {
      final container = _container(
        _Config(
          settings: const Settings(
            home: HomeSettings(
              folderSources: {'local'},
              favoriteEntries: ['local:two'],
            ),
          ),
        ),
      );
      await container.read(configProvider.future);

      final sections = container.read(sectionsProvider);
      expect(sections.first.entries.map((node) => node.id), ['local:two']);
      // The folders of the "Accueil" section are untouched by the pinning.
      final folders = sections.last.entries;
      expect(folders.single, isA<CatalogFolder>());
      expect((folders.single as CatalogFolder).badge, '3');
    });

    test('removing a tile from the list unpins it for good', () async {
      final container = _container(
        _Config(
          settings: const Settings(
            home: HomeSettings(filters: true, favoriteEntries: ['local:two']),
          ),
        ),
      );
      await container.read(configProvider.future);

      await container.read(settingsActionsProvider).removeFromList('local:two');

      final persisted = container.read(configProvider).value!.settings;
      expect(persisted.home.hiddenEntryIds, {'local:two'});
      expect(persisted.home.favoriteEntries, isEmpty);
      expect(_sectionIds(container), [
        ['local:one'],
        ['local:three'],
      ]);
    });
  });

  group('input', () {
    Future<(ProviderContainer, _Config, ManualInputService)> setUpShell(
      Settings settings,
    ) async {
      final input = ManualInputService();
      await input.start([]);
      final config = _Config(settings: settings);
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => config),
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
      return (container, config, input);
    }

    test('Y pins the selected tile and persists it', () async {
      final (container, config, _) = await setUpShell(
        const Settings(home: HomeSettings(filters: true)),
      );
      final shell = container.read(shellControllerProvider.notifier);

      shell.navigate(NavKey.y);
      await pumpEventQueue();

      expect(config.saved, hasLength(1));
      expect(config.saved.single.settings.home.favoriteEntries, ['local:one']);
      expect(_sectionIds(container).first, ['local:one']);
    });

    test('the cursor stays in its section when the row appears', () async {
      final (container, _, _) = await setUpShell(
        const Settings(home: HomeSettings(filters: true)),
      );
      final shell = container.read(shellControllerProvider.notifier);

      expect(container.read(focusProvider).currentSection?.name, 'All');
      shell.navigate(NavKey.r); // All → Apps
      shell.navigate(NavKey.r); // Apps → Games
      expect(container.read(focusProvider).currentSection?.name, 'Games');

      shell.navigate(NavKey.y);
      await pumpEventQueue();

      // The row is inserted below "All": the section index may shift, the
      // section under the cursor may not.
      final focus = container.read(focusProvider);
      expect(focus.currentSection?.name, 'Games');
      expect(focus.selectedNode?.id, 'local:three');
    });

    test('Y twice unpins the tile', () async {
      final (container, config, _) = await setUpShell(
        const Settings(home: HomeSettings(filters: true)),
      );
      final shell = container.read(shellControllerProvider.notifier);

      shell.navigate(NavKey.y);
      await pumpEventQueue();
      expect(_sectionIds(container).first, ['local:one']);

      shell.navigate(NavKey.y);
      await pumpEventQueue();

      expect(config.saved.last.settings.home.favoriteEntries, isEmpty);
      expect(_sectionIds(container).first, ['local:one', 'local:two']);
    });

    test('Y on the dock and on a folder pins nothing', () async {
      final (container, config, _) = await setUpShell(
        const Settings(home: HomeSettings(folderSources: {'local'})),
      );
      final shell = container.read(shellControllerProvider.notifier);

      shell.navigate(NavKey.y); // the only tile is the local folder
      await pumpEventQueue();
      expect(config.saved, isEmpty);

      shell.navigate(NavKey.down); // tiles → dock
      shell.navigate(NavKey.y);
      await pumpEventQueue();
      expect(config.saved, isEmpty);
    });
  });

  testWidgets('the title band says a pinned tile is a favourite', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);

    final entries = [
      const MenuEntry(
        id: 'one',
        title: 'One',
        exec: 'one',
      ).toCatalogApplication(),
      const MenuEntry(
        id: 'two',
        title: 'Two',
        exec: 'two',
      ).toCatalogApplication(),
    ];
    Widget row(int selected) => MaterialApp(
      home: Scaffold(
        body: LauncherScope(
          theme: LauncherTheme(accent: Colors.cyan),
          strings: const AppStrings('en'),
          assetsRoot: '/unused',
          child: LauncherStyleScope(
            unit: ResponsiveMetrics.of(const Size(1920, 1080)).scale,
            child: TileRow(
              entries: entries,
              selectedIndex: selected,
              metrics: ResponsiveMetrics.of(const Size(1920, 1080)),
              focused: true,
              favorites: const {'local:one'},
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(row(1));

    // Favourite tiles wear a star badge (aligned with grid mode), even when
    // another tile is selected; selecting it also shows the title-band badge.
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    await tester.pumpWidget(row(0));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(2));
    expect(find.text('Favorite'), findsOneWidget);
  });

  testWidgets(
    'pinning the first favourite keeps TileRow alive and only rebuilds the toggled tile',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1920, 1080);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      final config = _Config();
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(() => config),
          assetsRootProvider.overrideWithValue('/unused'),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: HomeContainer()),
        ),
      );
      await tester.pumpAndSettle();

      final rowStateBefore = tester.state(find.byType(TileRow));
      expect(container.read(focusProvider).sectionIndex, 0);

      final rebuilt = <String, int>{};
      debugOnRebuildDirtyWidget = (element, _) {
        final type = element.widget.runtimeType.toString();
        rebuilt[type] = (rebuilt[type] ?? 0) + 1;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      // Pin the first favourite: inserts "Favorites" at index 0, shifting "All"
      // from sectionIndex 0 -> 1.
      final current = container.read(settingsProvider);
      await container
          .read(configProvider.notifier)
          .saveSettings(
            current.copyWith(
              home: current.home.copyWith(favoriteEntries: ['local:one']),
            ),
          );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      debugOnRebuildDirtyWidget = null;

      expect(container.read(focusProvider).sectionIndex, 1);
      expect(
        identical(tester.state(find.byType(TileRow)), rowStateBefore),
        isTrue,
        reason: 'TileRow must not be torn down when sectionIndex shifts 0 -> 1',
      );
      expect(rebuilt['HomeScreen'], isNull);
      expect(rebuilt['HomeContainer'], isNull);
      expect(rebuilt['Dock'], isNull);
      expect(rebuilt['CatalogTile'], 1);
    },
  );
}
