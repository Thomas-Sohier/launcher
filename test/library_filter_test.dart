// Filters of the "All software" grid: who belongs to which, the cycling that
// skips the empty ones, and L/R inside the grid, which pick the filter instead
// of the section.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/dock_action.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:toml/toml.dart';

CatalogApplication _app(String id, CatalogSourceKind kind, {String? group}) =>
    CatalogApplicationAdapter(
      namespace: kind.name,
      sourceId: id,
      source: CatalogSource(kind: kind, groupId: group),
      title: id,
      launchSpec: ApplicationLaunchSpec(executable: id),
    );

/// Config with twelve local entries and one more, so the row ends on the "All
/// software" tile.
class _Config extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(home: HomeSettings(filters: true)),
    sections: [
      MenuSection(
        name: 'Apps',
        entries: [
          for (var i = 0; i <= HomeSettings.defaultRowLimit; i++)
            MenuEntry(id: 'e$i', title: 'E$i', exec: 'e$i'),
        ],
      ),
      const MenuSection(
        name: 'Tools',
        entries: [MenuEntry(id: 'shell', title: 'Shell', exec: 'sh')],
      ),
    ],
  );
}

void main() {
  test('folders, the setting and the filter share one table of names', () {
    final apps = [
      _app('1', CatalogSourceKind.pcGame),
      _app('2', CatalogSourceKind.manual),
      _app('3', CatalogSourceKind.steam),
      _app('4', CatalogSourceKind.flatpak),
      _app('5', CatalogSourceKind.desktop),
      _app('6', CatalogSourceKind.emulation),
      _app('7', CatalogSourceKind.other),
    ];
    final nodes = CatalogOrganizer(
      LibraryFilter.folders.map((category) => category.name).toSet(),
      (category) => category.label,
    ).organize(apps);

    // One folder per category, each holding what its filter matches.
    expect(
      nodes.whereType<CatalogFolder>().map((folder) => folder.title),
      LibraryFilter.folders.map((category) => category.label),
    );
    for (final folder in nodes.whereType<CatalogFolder>()) {
      final category = LibraryFilter.folders.singleWhere(
        (c) => folder.id == 'folder:${c.name}',
      );
      expect(
        folder.children.cast<CatalogApplication>(),
        apps.where(category.matches).toList(),
      );
    }
    // `other` is never grouped; older names still group their share.
    expect(nodes.whereType<CatalogApplication>().single.id, 'other:7');
    expect(CatalogOrganizer.grouped({'local', 'flatpak'}), [
      LibraryFilter.pcGames,
      LibraryFilter.applications,
      LibraryFilter.mine,
    ]);
  });

  group('membership', () {
    final steam = _app('s', CatalogSourceKind.steam);
    final emulated = _app('r', CatalogSourceKind.emulation);
    final pcGame = _app('g', CatalogSourceKind.pcGame);
    final flatpak = _app('f', CatalogSourceKind.flatpak);
    final desktop = _app('d', CatalogSourceKind.desktop);
    final added = _app('m', CatalogSourceKind.manual);
    final all = [steam, emulated, pcGame, flatpak, desktop, added];

    List<CatalogApplication> kept(LibraryFilter filter) => filter.apply(all);

    test('each filter keeps its own applications', () {
      expect(kept(LibraryFilter.all), all);
      expect(kept(LibraryFilter.games), [steam, emulated, pcGame]);
      expect(kept(LibraryFilter.steam), [steam]);
      expect(kept(LibraryFilter.emulation), [emulated]);
      expect(kept(LibraryFilter.pcGames), [pcGame]);
      expect(kept(LibraryFilter.applications), [flatpak, desktop]);
      expect(kept(LibraryFilter.mine), [added]);
    });

    test('step wraps around and skips the empty filters', () {
      final apps = [steam, flatpak];
      expect(LibraryFilter.all.step(1, apps), LibraryFilter.games);
      expect(LibraryFilter.games.step(1, apps), LibraryFilter.steam);
      expect(LibraryFilter.steam.step(1, apps), LibraryFilter.applications);
      expect(LibraryFilter.applications.step(1, apps), LibraryFilter.all);
      expect(LibraryFilter.all.step(-1, apps), LibraryFilter.applications);
      expect(LibraryFilter.applications.step(-1, apps), LibraryFilter.steam);
    });

    test('step stays put when no other filter has anything', () {
      expect(LibraryFilter.all.step(1, const []), LibraryFilter.all);
    });
  });

  test('an old all_software_sort key is ignored', () {
    final config = LauncherConfig.fromMap(
      TomlDocument.parse('[settings]\nall_software_sort = "title"').toMap(),
    );
    expect(config.settings, const Settings());
    expect(
      LauncherConfig(
        settings: config.settings,
        sections: const [],
      ).toMap().toString(),
      isNot(contains('all_software_sort')),
    );
  });

  group('grid', () {
    Future<ProviderContainer> setUp() async {
      final input = ManualInputService();
      await input.start([]);
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(_Config.new),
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
      return container;
    }

    /// Opens the "All software" tile, last of the first row.
    void openAllSoftware(ProviderContainer container) {
      final shell = container.read(shellControllerProvider.notifier);
      for (var i = 0; i < HomeSettings.defaultRowLimit; i++) {
        shell.navigate(NavKey.right);
      }
      shell.navigate(NavKey.a);
      expect(
        container.read(focusProvider).currentFolder,
        isA<AllSoftwareFolder>(),
      );
    }

    test('L and R change the filter, skipping the empty ones', () async {
      final container = await setUp();
      final shell = container.read(shellControllerProvider.notifier);
      openAllSoftware(container);
      final total = container.read(focusProvider).currentEntries.length;

      // Only "All" and "My additions" hold local entries.
      shell.navigate(NavKey.r);
      var focus = container.read(focusProvider);
      expect(focus.libraryFilter, LibraryFilter.mine);
      expect(focus.currentEntries, hasLength(total));
      expect(focus.currentSection?.name, 'All');

      shell.navigate(NavKey.r);
      expect(container.read(focusProvider).libraryFilter, LibraryFilter.all);

      shell.navigate(NavKey.l);
      focus = container.read(focusProvider);
      expect(focus.libraryFilter, LibraryFilter.mine);
      expect(focus.currentSection?.name, 'All');
    });

    test('the filter is back to "All" when the grid reopens', () async {
      final container = await setUp();
      final shell = container.read(shellControllerProvider.notifier);
      openAllSoftware(container);
      shell.navigate(NavKey.r);
      shell.navigate(NavKey.b);
      expect(container.read(focusProvider).libraryFilter, LibraryFilter.all);

      shell.navigate(NavKey.a);
      expect(container.read(focusProvider).libraryFilter, LibraryFilter.all);
    });

    test('the dock opens the grid with every application, B leaves', () async {
      final container = await setUp();
      final shell = container.read(shellControllerProvider.notifier);
      final all = container.read(allSoftwareProvider);

      shell.navigate(NavKey.down);
      expect(container.read(focusProvider).selectedDock, DockAction.library);
      shell.navigate(NavKey.a);
      var focus = container.read(focusProvider);
      expect(focus.currentFolder?.id, all.id);
      expect(focus.currentFolder?.children, all.children);
      expect(focus.libraryFilter, LibraryFilter.all);
      expect(focus.currentEntries, hasLength(all.children.length));

      shell.navigate(NavKey.b);
      focus = container.read(focusProvider);
      expect(focus.currentFolder, isNull);
      expect(focus.isFolderOpen, isFalse);
    });

    test('outside the grid, L/R still change the section', () async {
      final container = await setUp();

      final shell = container.read(shellControllerProvider.notifier);
      // "All" leads the cycle, then the configured sections.
      expect(container.read(focusProvider).currentSection?.name, 'All');
      shell.navigate(NavKey.r);
      expect(container.read(focusProvider).currentSection?.name, 'Apps');
      shell.navigate(NavKey.r);
      expect(container.read(focusProvider).currentSection?.name, 'Tools');
    });

    test('LibrarySort orders case-insensitively and wraps around', () {
      final b = _app('b', CatalogSourceKind.manual);
      const c = CatalogApplicationAdapter(
        namespace: 'local',
        sourceId: 'c',
        source: CatalogSource(kind: CatalogSourceKind.manual),
        title: 'alpha',
        launchSpec: ApplicationLaunchSpec(executable: 'c'),
      );
      const a = CatalogApplicationAdapter(
        namespace: 'local',
        sourceId: 'a',
        source: CatalogSource(kind: CatalogSourceKind.manual),
        title: 'Zelda',
        launchSpec: ApplicationLaunchSpec(executable: 'a'),
      );
      final list = [b, c, a];
      expect(LibrarySort.defaultOrder.apply(list), list);
      expect(LibrarySort.alphabetical.apply(list), [c, b, a]);
      expect(LibrarySort.reverseAlphabetical.apply(list), [a, b, c]);
      expect(LibrarySort.defaultOrder.next(), LibrarySort.alphabetical);
      expect(LibrarySort.alphabetical.next(), LibrarySort.reverseAlphabetical);
      expect(LibrarySort.reverseAlphabetical.next(), LibrarySort.playTime);
      expect(LibrarySort.playTime.next(), LibrarySort.defaultOrder);
    });

    test('+ cycles sort order and resets tileIndex inside the grid', () async {
      final container = await setUp();
      final shell = container.read(shellControllerProvider.notifier);
      openAllSoftware(container);
      shell.navigate(NavKey.right);
      expect(container.read(focusProvider).tileIndex, 1);

      shell.navigate(NavKey.plus);
      final focus = container.read(focusProvider);
      expect(focus.librarySort, LibrarySort.alphabetical);
      expect(focus.tileIndex, 0);
      final titles = [for (final n in focus.currentEntries) n.title];
      expect(
        titles,
        [...titles]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      );

      shell.navigate(NavKey.plus);
      expect(
        container.read(focusProvider).librarySort,
        LibrarySort.reverseAlphabetical,
      );

      shell.navigate(NavKey.plus);
      expect(container.read(focusProvider).librarySort, LibrarySort.playTime);

      shell.navigate(NavKey.plus);
      expect(
        container.read(focusProvider).librarySort,
        LibrarySort.defaultOrder,
      );
    });

    test('- opens search keyboard and B clears query before leaving', () async {
      final container = await setUp();
      final shell = container.read(shellControllerProvider.notifier);
      openAllSoftware(container);
      final total = container.read(focusProvider).currentEntries.length;

      shell.navigate(NavKey.minus);
      final entry = container.read(textEntryProvider);
      expect(entry, isNotNull);
      expect(entry!.request.allowEmpty, isTrue);

      final textNotifier = container.read(textEntryProvider.notifier);
      textNotifier.edit((model) => model.insert('e1'));
      expect(textNotifier.submit(), isTrue);
      await pumpEventQueue();

      var focus = container.read(focusProvider);
      expect(focus.libraryQuery, 'e1');
      expect(focus.tileIndex, 0);
      expect(focus.currentEntries.length, lessThan(total));
      expect(
        focus.currentEntries.every((n) => n.title.toLowerCase().contains('e1')),
        isTrue,
      );

      // First B clears the search query while staying in "All software".
      shell.navigate(NavKey.b);
      focus = container.read(focusProvider);
      expect(focus.currentFolder, isA<AllSoftwareFolder>());
      expect(focus.libraryQuery, isEmpty);
      expect(focus.currentEntries, hasLength(total));

      // Second B leaves "All software".
      shell.navigate(NavKey.b);
      expect(container.read(focusProvider).currentFolder, isNull);
    });

    test('sort and search reset when closing and reopening the grid', () async {
      final container = await setUp();
      openAllSoftware(container);
      final focusNotifier = container.read(focusProvider.notifier);
      focusNotifier.cycleLibrarySort();
      focusNotifier.setLibraryQuery('e1');
      expect(
        container.read(focusProvider).librarySort,
        LibrarySort.alphabetical,
      );
      expect(container.read(focusProvider).libraryQuery, 'e1');

      focusNotifier.back();
      expect(
        container.read(focusProvider).librarySort,
        LibrarySort.defaultOrder,
      );
      expect(container.read(focusProvider).libraryQuery, isEmpty);

      expect(focusNotifier.openSelectedFolder(), isTrue);
      expect(
        container.read(focusProvider).currentFolder,
        isA<AllSoftwareFolder>(),
      );
      expect(
        container.read(focusProvider).librarySort,
        LibrarySort.defaultOrder,
      );
      expect(container.read(focusProvider).libraryQuery, isEmpty);
    });

    test(
      'pageUp and pageDown jump by rows inside an open folder grid',
      () async {
        final container = await setUp();
        openAllSoftware(container);
        final focus = container.read(focusProvider.notifier);
        focus.setTilesPerRow(3);

        expect(focus.pageUp(), isFalse);
        expect(focus.pageDown(), isTrue);
        expect(container.read(focusProvider).tileIndex, 9);
        expect(focus.pageDown(), isTrue);
        final last = container.read(focusProvider).currentEntries.length - 1;
        expect(container.read(focusProvider).tileIndex, last);
        expect(focus.pageDown(), isFalse);
        expect(focus.pageUp(2), isTrue);
        expect(container.read(focusProvider).tileIndex, last - 6);
      },
    );
  });
}
