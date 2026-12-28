import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

CatalogApplication _app(
  String id,
  String title, {
  CatalogSourceKind kind = CatalogSourceKind.manual,
}) => CatalogApplicationAdapter(
  namespace: kind == CatalogSourceKind.manual ? 'local' : kind.name,
  sourceId: id,
  source: CatalogSource(kind: kind),
  title: title,
  launchSpec: ApplicationLaunchSpec(executable: id),
);

class _TestConfig extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(home: HomeSettings(filters: true)),
    sections: const [
      MenuSection(
        name: 'Apps',
        entries: [
          MenuEntry(id: 'alpha', title: 'Alpha Quest', exec: '/bin/alpha'),
          MenuEntry(id: 'beta', title: 'Beta Runner', exec: '/bin/beta'),
          MenuEntry(id: 'gamma', title: 'Gamma Quest', exec: '/bin/gamma'),
          MenuEntry(id: 'delta', title: 'Delta Zero', exec: '/bin/delta'),
        ],
      ),
    ],
  );
}

void main() {
  group('LibrarySort.playTime', () {
    test('orders descending by total playtime with alphabetical tie-break', () {
      final alpha = _app('a', 'Alpha');
      final beta = _app('b', 'beta');
      final gamma = _app('c', 'Gamma');
      final delta = _app('d', 'delta');
      final apps = [gamma, alpha, delta, beta];

      final sorted = LibrarySort.playTime.apply(
        apps,
        playTimes: const {
          'local:b': Duration(hours: 2),
          'local:c': Duration(hours: 5),
          'local:d': Duration(hours: 2),
        },
      );

      expect(sorted.map((a) => a.title).toList(), [
        'Gamma',
        'beta',
        'delta',
        'Alpha',
      ]);
    });

    test('treats missing playtime entries as zero and breaks ties by id', () {
      final first = _app('z', 'Same');
      final second = _app('a', 'same');
      final sorted = LibrarySort.playTime.apply([first, second]);
      expect(sorted.map((a) => a.id).toList(), ['local:a', 'local:z']);
    });
  });

  group('All software grid integration', () {
    Future<ProviderContainer> createContainer(
      Map<String, Duration> initialPlayTimes,
    ) async {
      final input = ManualInputService();
      await input.start([]);
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(_TestConfig.new),
          playTimeStoreProvider.overrideWithValue(
            MemoryPlayTimeStore(initialPlayTimes),
          ),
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
      await container.read(playTimeProvider.future);
      return container;
    }

    test(
      'combines playtime sort, search query, and B clear before exit',
      () async {
        final container = await createContainer(const {
          'local:alpha': Duration(minutes: 20),
          'local:beta': Duration(hours: 3),
          'local:gamma': Duration(hours: 1),
        });
        final shell = container.read(shellControllerProvider.notifier);

        expect(container.read(focusProvider.notifier).openLibrary(), isTrue);
        expect(
          container.read(focusProvider).currentFolder,
          isA<AllSoftwareFolder>(),
        );

        // Cycle defaultOrder -> alphabetical -> reverseAlphabetical -> playTime.
        shell.navigate(NavKey.plus);
        shell.navigate(NavKey.plus);
        shell.navigate(NavKey.plus);
        var focus = container.read(focusProvider);
        expect(focus.librarySort, LibrarySort.playTime);
        expect(focus.currentEntries.map((n) => n.title).toList(), [
          'Beta Runner',
          'Gamma Quest',
          'Alpha Quest',
          'Delta Zero',
        ]);

        // Open search via '-' and filter case-insensitively on 'quest'.
        shell.navigate(NavKey.minus);
        final textNotifier = container.read(textEntryProvider.notifier);
        textNotifier.edit((m) => m.insert('qUeSt'));
        expect(textNotifier.submit(), isTrue);
        await pumpEventQueue();

        focus = container.read(focusProvider);
        expect(focus.libraryQuery, 'qUeSt');
        expect(focus.currentEntries.map((n) => n.title).toList(), [
          'Gamma Quest',
          'Alpha Quest',
        ]);

        // First B clears query while keeping sort active.
        shell.navigate(NavKey.b);
        focus = container.read(focusProvider);
        expect(focus.currentFolder, isA<AllSoftwareFolder>());
        expect(focus.libraryQuery, isEmpty);
        expect(focus.librarySort, LibrarySort.playTime);
        expect(focus.currentEntries, hasLength(4));

        // Second B leaves the grid and resets sort back to default.
        shell.navigate(NavKey.b);
        focus = container.read(focusProvider);
        expect(focus.currentFolder, isNull);
        expect(focus.librarySort, LibrarySort.defaultOrder);
        expect(focus.libraryQuery, isEmpty);
      },
    );
  });
}
