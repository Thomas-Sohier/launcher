// Filters of the "All software" grid: who belongs to which, the cycling that
// skips the empty ones, and L/R inside the grid, which pick the filter instead
// of the section.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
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
    settings: const Settings(),
    sections: [
      MenuSection(
        name: 'Apps',
        entries: [
          for (var i = 0; i <= Settings.defaultHomeRowLimit; i++)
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
  group('membership', () {
    final steam = _app('s', CatalogSourceKind.steam);
    final emulated = _app('r', CatalogSourceKind.emulation);
    final pcGame = _app('g', CatalogSourceKind.local, group: gamesGroupId);
    final flatpak = _app('f', CatalogSourceKind.flatpak);
    final desktop = _app('d', CatalogSourceKind.desktop);
    final added = _app('m', CatalogSourceKind.local);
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
      for (var i = 0; i < Settings.defaultHomeRowLimit; i++) {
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
      expect(focus.currentSection?.name, 'Apps');

      shell.navigate(NavKey.r);
      expect(container.read(focusProvider).libraryFilter, LibraryFilter.all);

      shell.navigate(NavKey.l);
      focus = container.read(focusProvider);
      expect(focus.libraryFilter, LibraryFilter.mine);
      expect(focus.currentSection?.name, 'Apps');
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

    test('outside the grid, L/R still change the section', () async {
      final container = await setUp();

      container.read(shellControllerProvider.notifier).navigate(NavKey.r);

      expect(container.read(focusProvider).currentSection?.name, 'Tools');
    });
  });
}
