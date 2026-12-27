// Launch history: the file it lives in, what counts as a launch, and the
// order it gives the home rows (last launched first, "All software" tile).

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/home_order.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:toml/toml.dart';

import 'support/lifecycle_fakes.dart';

CatalogApplication _app(String id) => CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: id,
  source: const CatalogSource(kind: CatalogSourceKind.manual),
  title: id,
  launchSpec: ApplicationLaunchSpec(executable: id),
);

List<String> _ids(Iterable<CatalogNode> nodes) => [
  for (final node in nodes) node.id,
];

class _Config extends ConfigNotifier {
  _Config(this.entries, {this.settings = const Settings()});

  final List<String> entries;
  final Settings settings;

  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: settings,
    sections: [
      MenuSection(
        name: 'Apps',
        entries: [
          for (final id in entries) MenuEntry(id: id, title: id, exec: id),
        ],
      ),
    ],
  );

  /// Applies the settings without touching config.toml.
  @override
  Future<void> saveSettings(Settings newSettings) async {
    state = AsyncData(
      LauncherConfig(
        settings: newSettings,
        sections: state.value?.sections ?? const [],
      ),
    );
  }
}

LifecycleSnapshot _snapshot(String id, LifecycleState state) =>
    FollowedSession(state: state, applicationId: id, title: id);

Future<({ProviderContainer container, MemoryLaunchHistoryStore store})> _setUp(
  List<String> entries, {
  List<String> recent = const [],
  Settings settings = const Settings(),
  List<Override> overrides = const [],
}) async {
  final store = MemoryLaunchHistoryStore(recent);
  final container = ProviderContainer(
    overrides: [
      configProvider.overrideWith(() => _Config(entries, settings: settings)),
      launchHistoryStoreProvider.overrideWithValue(store),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await container.read(configProvider.future);
  await container.read(launchHistoryProvider.future);
  return (container: container, store: store);
}

void main() {
  group('order', () {
    test('last launched first, the others keep their order', () {
      final apps = [for (final id in 'abcde'.split('')) _app(id)];

      expect(_ids(byRecency(apps, const ['local:d', 'local:b', 'gone'])), [
        'local:d',
        'local:b',
        'local:a',
        'local:c',
        'local:e',
      ]);
      expect(_ids(byRecency(apps, const [])), _ids(apps));
    });

    test('a folder ranks as its most recently launched child', () {
      final folder = CatalogFolderNode(
        id: 'folder:local',
        title: 'PC local',
        children: [_app('a'), _app('b')],
      );
      final nodes = <CatalogNode>[_app('c'), folder, _app('d')];

      expect(_ids(byRecency(nodes, const ['local:d', 'local:b', 'local:c'])), [
        'local:d',
        'folder:local',
        'local:c',
      ]);
    });

    test('a row longer than the limit ends on the All software tile', () {
      final apps = [for (var i = 0; i < 14; i++) _app('$i')];
      final all = AllSoftwareFolder(title: 'All', children: apps);

      expect(withAllSoftware(apps.take(12).toList(), all, 12), hasLength(12));
      final row = withAllSoftware(apps, all, 12);
      expect(row, hasLength(HomeSettings.defaultRowLimit + 1));
      final tile = row.last as AllSoftwareFolder;
      expect(tile.children, all.children);
      // Its preview prefers what the row does not show.
      expect(tile.shown, {for (final app in apps.take(12)) app.id});
      expect(all.id, 'folder:all');
      expect(all.badge, '14');
    });
  });

  group('file', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('launch_history_test');
      addTearDown(() => dir.deleteSync(recursive: true));
    });

    test('lives under XDG_STATE_HOME, else ~/.local/state', () {
      expect(
        FileLaunchHistoryStore(
          environment: {'HOME': '/home/kiosk', 'XDG_STATE_HOME': '/state'},
        ).path,
        '/state/switch-launcher/history.json',
      );
      expect(
        FileLaunchHistoryStore(environment: {'HOME': '/home/kiosk'}).path,
        '/home/kiosk/.local/state/switch-launcher/history.json',
      );
    });

    test('round-trips, and a missing or damaged file is empty', () async {
      final store = FileLaunchHistoryStore(path: '${dir.path}/a/history.json');
      expect(await store.read(), isEmpty);

      final at = DateTime.utc(2026, 10, 22, 15, 7);
      await store.write([
        LaunchRecord('local:b', title: 'B', at: at),
        const LaunchRecord('local:a'),
      ]);
      expect(await store.read(), [
        LaunchRecord('local:b', title: 'B', at: at),
        const LaunchRecord('local:a'),
      ]);
      expect(File('${store.path}.part').existsSync(), isFalse);

      // A version 1 file holds bare ids: the order survives, the times do not.
      File(store.path).writeAsStringSync('{"version":1,"recent":["local:a"]}');
      expect(await store.read(), [const LaunchRecord('local:a')]);

      File(store.path).writeAsStringSync('{not json');
      expect(await store.read(), isEmpty);
      File(store.path).writeAsStringSync('{"recent": "local:a"}');
      expect(await store.read(), isEmpty);
    });
  });

  group('recording', () {
    test('an application counts once its window is up, once per run', () async {
      final (:container, :store) = await _setUp(const []);
      Future<void> emit(String id, LifecycleState state) async {
        container
            .read(launchHistoryProvider.notifier)
            .observe(_snapshot(id, state));
        await pumpEventQueue();
      }

      await emit('local:a', LifecycleState.starting);
      await emit('local:a', LifecycleState.failed);
      expect(container.read(launchHistoryProvider).value, isEmpty);

      await emit('local:b', LifecycleState.starting);
      await emit('local:b', LifecycleState.running);
      // Pausing and resuming the same run is not a new launch.
      await emit('local:b', LifecycleState.paused);
      await emit('local:b', LifecycleState.running);
      await emit('local:b', LifecycleState.stopped);
      await emit('local:c', LifecycleState.running);
      await emit('local:c', LifecycleState.stopped);
      await emit('local:b', LifecycleState.running);

      expect(store.ids, ['local:b', 'local:c']);
      // Recording stamps the launch, so the home can say how long ago.
      expect(container.read(lastLaunchProvider)?.id, 'local:b');
      expect(container.read(lastLaunchProvider)?.at, isNotNull);
    });

    test('the history keeps the most recent entries only', () async {
      final (:container, :store) = await _setUp(
        const [],
        recent: [for (var i = 0; i < LaunchHistoryStore.maxEntries; i++) '$i'],
      );

      await container.read(launchHistoryProvider.notifier).record('new');

      expect(store.ids, hasLength(LaunchHistoryStore.maxEntries));
      expect(store.ids.first, 'new');
      expect(store.ids.last, '${LaunchHistoryStore.maxEntries - 2}');
    });
  });

  test('the shell records what the lifecycle controller runs', () async {
    final controller = _Controller();
    addTearDown(controller.dispose);
    final input = ManualInputService();
    await input.start([]);
    addTearDown(input.dispose);
    final (:container, :store) = await _setUp(
      const ['a'],
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        compositorWarningProvider.overrideWithValue(null),
      ],
    );
    container.read(shellControllerProvider);

    controller.emit(_snapshot('local:a', LifecycleState.running));
    await pumpEventQueue();

    expect(store.ids, ['local:a']);
  });

  group('home rows', () {
    test('a launch moves its tile first and the cursor follows it', () async {
      final (:container, store: _) = await _setUp(const ['a', 'b', 'c']);
      final focus = container.read(focusProvider.notifier);
      focus.right();
      focus.right();
      expect(container.read(focusProvider).selectedNode?.id, 'local:c');

      container
          .read(launchHistoryProvider.notifier)
          .observe(_snapshot('local:c', LifecycleState.running));
      await pumpEventQueue();

      expect(_ids(container.read(sectionsProvider).single.entries), [
        'local:c',
        'local:a',
        'local:b',
      ]);
      expect(container.read(focusProvider).tileIndex, 0);
    });

    test('a long row ends on All software, which opens everything', () async {
      final ids = [for (var i = 0; i < 14; i++) 'app$i'];
      final (:container, store: _) = await _setUp(
        ids,
        recent: const ['local:app13'],
      );

      final row = container.read(sectionsProvider).single.entries;
      expect(row, hasLength(HomeSettings.defaultRowLimit + 1));
      expect(row.first.id, 'local:app13');
      expect(row.last, isA<AllSoftwareFolder>());
      expect(row.last.title, 'All software');

      final focus = container.read(focusProvider.notifier);
      for (var i = 0; i < HomeSettings.defaultRowLimit; i++) {
        focus.right();
      }
      expect(focus.openSelectedFolder(), isTrue);
      final grid = container.read(focusProvider).currentEntries;
      expect(_ids(grid), [
        'local:app13',
        for (var i = 0; i < 13; i++) 'local:app$i',
      ]);
    });

    test(
      'favourites follow the last launches, then the pinned order',
      () async {
        final (:container, store: _) = await _setUp(
          const ['a', 'b', 'c'],
          recent: const ['local:c'],
          settings: const Settings(
            home: HomeSettings(
              favoriteEntries: ['local:b', 'local:a', 'local:c'],
            ),
          ),
        );

        expect(_ids(container.read(sectionsProvider).first.entries), [
          'local:c',
          'local:b',
          'local:a',
        ]);
      },
    );

    test(
      'the config order leaves rows, folders and favourites alone',
      () async {
        final ids = [for (var i = 0; i < 13; i++) 'app$i'];
        final (:container, store: _) = await _setUp(
          ids,
          recent: const ['local:app12', 'local:app3'],
          settings: const Settings(
            home: HomeSettings(
              order: HomeOrder.config,
              favoriteEntries: ['local:app1', 'local:app3'],
            ),
          ),
        );

        final sections = container.read(sectionsProvider);
        expect(_ids(sections.first.entries), ['local:app1', 'local:app3']);
        final row = sections.last.entries;
        expect(_ids(row.take(HomeSettings.defaultRowLimit)), [
          for (var i = 0; i < HomeSettings.defaultRowLimit; i++) 'local:app$i',
        ]);
        // The grid keeps its own order, which still follows the history.
        expect(_ids((row.last as CatalogFolder).children.take(2)), [
          'local:app12',
          'local:app3',
        ]);
      },
    );

    test('the Settings row switches the order back and forth', () async {
      final (:container, store: _) = await _setUp(
        const ['a', 'b', 'c'],
        recent: const ['local:c'],
        settings: const Settings(home: HomeSettings(folderSources: {'local'})),
      );
      List<String> folder() => _ids(
        (container.read(sectionsProvider).single.entries.single
                as CatalogFolder)
            .children,
      );
      final actions = container.read(settingsActionsProvider);
      expect(folder(), ['local:c', 'local:a', 'local:b']);

      final row = [
        for (final category in kSettingsSchema) ...category.rows,
      ].firstWhere((r) => r.label == 'Tile order');
      await actions.saveEdit(row, HomeOrder.config.index);
      expect(container.read(settingsProvider).home.order, HomeOrder.config);
      expect(folder(), ['local:a', 'local:b', 'local:c']);

      await actions.saveEdit(row, HomeOrder.recent.index);
      expect(container.read(settingsProvider).home.order, HomeOrder.recent);
      expect(folder(), ['local:c', 'local:a', 'local:b']);
    });

    test('home_order parses, defaults and round-trips', () {
      Settings parse(String toml) =>
          LauncherConfig.fromMap(TomlDocument.parse(toml).toMap()).settings;

      expect(const Settings().home.order, HomeOrder.recent);
      expect(
        parse('[settings]\nhome_order = "config"').home.order,
        HomeOrder.config,
      );
      expect(parse('[settings]\nhome_order = 3').home.order, HomeOrder.recent);
      const settings = Settings(home: HomeSettings(order: HomeOrder.config));
      final reloaded = parse(
        TomlDocument.fromMap(
          LauncherConfig(settings: settings, sections: const []).toMap(),
        ).toString(),
      );
      expect(reloaded.home.order, HomeOrder.config);
    });

    test('folders take the place of their last launched child', () async {
      final (:container, store: _) = await _setUp(
        const ['a', 'b'],
        recent: const ['local:b'],
        settings: const Settings(home: HomeSettings(folderSources: {'local'})),
      );

      final folder =
          container.read(sectionsProvider).single.entries.single
              as CatalogFolder;
      expect(_ids(folder.children), ['local:b', 'local:a']);
    });
  });
}

/// A lifecycle controller whose state the test sets.
class _Controller extends AppController {
  _Controller()
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  final _states = StreamController<LifecycleState>.broadcast();
  LifecycleSnapshot _snapshot = const NoSession();

  void emit(LifecycleSnapshot snapshot) {
    _snapshot = snapshot;
    _states.add(switch (snapshot) {
      FollowedSession(:final state) => state,
      NoSession() || PendingLaunch() => LifecycleState.stopped,
    });
  }

  @override
  Stream<LifecycleState> get onState => _states.stream;

  @override
  LifecycleSnapshot get snapshot => _snapshot;

  @override
  Future<void> dispose() async {
    await _states.close();
    await super.dispose();
  }
}
