import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/game_folders_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/features/games/models/game_folders_panel.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

/// In-memory file system: each folder maps to its subfolders.
class _FakeLibrary implements GameLibraryPort {
  @override
  Future<List<String>> applicationRoots() async => const [];

  _FakeLibrary({
    this.games = const [],
    Map<String, List<int>>? artwork,
    Map<String, List<String>>? pictures,
  }) : covers = artwork ?? {},
       pictures = pictures ?? {};

  final List<GameExecutable> games;

  /// Image bytes by game path; a game missing here has no picture.
  final Map<String, List<int>> covers;

  /// Pictures by folder, for the profile picture picker.
  final Map<String, List<String>> pictures;
  final scanned = <List<String>>[];

  static const _tree = {
    '/home/kiosk': ['/home/kiosk/Games', '/home/kiosk/Music'],
    '/home/kiosk/Games': ['/home/kiosk/Games/Celeste'],
    '/home/kiosk/Games/Celeste': <String>[],
    '/media/kiosk/USB': <String>[],
  };

  @override
  Future<List<String>> roots() async => ['/home/kiosk', '/media/kiosk/USB'];

  @override
  Future<List<String>> subfolders(String folder, {bool hidden = false}) async {
    final children = _tree[folder];
    if (children == null) throw const GameLibraryException('Permission denied');
    return children;
  }

  @override
  Future<List<String>> images(String folder) async {
    final children = _tree[folder];
    if (children == null) throw const GameLibraryException('Permission denied');
    return pictures[folder] ?? const [];
  }

  @override
  Future<List<String>> applications(String folder) async => const [];

  @override
  Future<List<GameExecutable>> scan(List<String> folders) async {
    scanned.add(folders);
    return games;
  }

  @override
  ApplicationLaunchSpec launchSpec(GameExecutable game) =>
      ApplicationLaunchSpec(executable: game.path);

  @override
  Future<GameArtwork?> artwork(GameExecutable game) async {
    final bytes = covers[game.path];
    if (bytes == null) return null;
    if (bytes.isEmpty) throw const GameLibraryException('Permission denied');
    return GameArtwork(Uint8List.fromList(bytes));
  }

  @override
  String get windowsGamesLabel => 'wine';
}

class _Config extends ConfigNotifier {
  _Config(this.settings);

  final Settings settings;

  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: settings,
    sections: const [
      MenuSection(
        name: 'Apps',
        entries: [MenuEntry(id: 'kodi', title: 'Kodi', exec: 'kodi')],
      ),
    ],
  );
}

const _celeste = GameExecutable(
  path: '/home/kiosk/Games/Celeste/Celeste',
  title: 'Celeste',
);

const _hades = GameExecutable(
  path: '/home/kiosk/Games/Hades/Hades',
  title: 'Hades',
);

List<int> _image(int tag) => [
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  tag,
];

/// Artwork of the tile [id] in the flat game row.
Uri? _artworkOf(ProviderContainer container, String id) => container
    .read(sectionsProvider)
    .last
    .entries
    .firstWhere((entry) => entry.id == id)
    .artwork;

Future<ProviderContainer> _container(
  Settings settings, {
  _FakeLibrary? library,
  String? artworkCache,
  List<Override> overrides = const [],
}) async {
  final dir = Directory.systemTemp.createTempSync('game_folders_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  final container = ProviderContainer(
    overrides: [
      gameArtworkCacheRootProvider.overrideWithValue(
        artworkCache ?? '${dir.path}/artwork',
      ),
      configLoaderProvider.overrideWithValue(
        ConfigLoader(explicitPath: '${dir.path}/config.toml'),
      ),
      configProvider.overrideWith(() => _Config(settings)),
      gameLibraryPortProvider.overrideWithValue(library ?? _FakeLibrary()),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await container.read(configProvider.future);
  return container;
}

void main() {
  group('configuration', () {
    test('game folders and the runner round-trip through TOML maps', () {
      final settings = Settings.fromMap(const {
        'game_folders': ['/games', ' /games ', '', '/mnt/usb'],
        'exe_runner': 'umu-run',
      });

      expect(settings.gameFolders, ['/games', '/mnt/usb']);
      expect(settings.exeRunner, 'umu-run');
      expect(Settings.fromMap(settings.toMap()), settings);
    });

    test('defaults to no folder and no Windows runner', () {
      final settings = Settings.fromMap(const {});

      expect(settings.gameFolders, isEmpty);
      expect(settings.exeRunner, isEmpty);
    });
  });

  group('catalogue', () {
    test(
      'found games get their own row after the configured sections',
      () async {
        final container = await _container(
          const Settings(gameFolders: ['/home/kiosk/Games']),
          library: _FakeLibrary(games: [_celeste]),
        );
        await container.read(gameExecutablesProvider.future);

        final sections = container.read(sectionsProvider);
        expect(sections.map((section) => section.name), ['Apps', 'Games']);
        final game = sections.last.entries.single as CatalogApplication;
        expect(game.id, 'games:${_celeste.path}');
        expect(game.title, 'Celeste');
        expect(game.source.kind, CatalogSourceKind.local);
        expect(game.launchSpec.executable, _celeste.path);
      },
    );

    test(
      'with local folders, games and additions get their own folders',
      () async {
        final container = await _container(
          const Settings(
            gameFolders: ['/home/kiosk/Games'],
            folderSources: {'local'},
          ),
          library: _FakeLibrary(games: [_celeste]),
        );
        await container.read(gameExecutablesProvider.future);

        // `local` (older configs) groups both the games and the additions.
        final folders = container
            .read(sectionsProvider)
            .single
            .entries
            .cast<CatalogFolder>();
        expect(folders.map((folder) => folder.title), [
          'PC games',
          'My additions',
        ]);
        expect(folders.first.children.map((child) => child.id), [
          'games:${_celeste.path}',
        ]);
        expect(folders.last.children.map((child) => child.id), ['local:kodi']);
      },
    );

    test('a hidden game stays out of the home list', () async {
      final container = await _container(
        Settings(
          gameFolders: const ['/home/kiosk/Games'],
          hiddenEntryIds: {'games:${_celeste.path}'},
        ),
        library: _FakeLibrary(games: [_celeste]),
      );
      await container.read(gameExecutablesProvider.future);

      expect(container.read(sectionsProvider).map((s) => s.name), ['Apps']);
    });

    test('no folder means no scan', () async {
      final library = _FakeLibrary(games: [_celeste]);
      final container = await _container(const Settings(), library: library);

      expect(await container.read(gameExecutablesProvider.future), isEmpty);
      expect(library.scanned, isEmpty);
    });

    test('artwork is cached by content and follows the games', () async {
      final cache = Directory.systemTemp.createTempSync('game_artwork_test');
      addTearDown(() => cache.deleteSync(recursive: true));
      File('${cache.path}/stale.img').writeAsBytesSync(_image(9));
      final library = _FakeLibrary(
        games: [_celeste, _hades],
        artwork: {_celeste.path: _image(1)},
      );
      final container = await _container(
        const Settings(gameFolders: ['/home/kiosk/Games']),
        library: library,
        artworkCache: cache.path,
      );
      // The tiles do not wait for their artwork.
      await container.read(gameExecutablesProvider.future);
      expect(_artworkOf(container, 'games:${_celeste.path}'), isNull);

      await container.read(gameArtworkProvider.future);
      final celeste = _artworkOf(container, 'games:${_celeste.path}')!;
      expect(File.fromUri(celeste).readAsBytesSync(), _image(1));
      expect(_artworkOf(container, 'games:${_hades.path}'), isNull);
      // Files of games no longer found leave the cache.
      expect(cache.listSync().map((file) => file.path), [celeste.toFilePath()]);

      // A cover replaced on disk gets a new file, the old one goes.
      library.covers[_celeste.path] = _image(2);
      container.invalidate(gameExecutablesProvider);
      await container.read(gameArtworkProvider.future);
      final replaced = _artworkOf(container, 'games:${_celeste.path}')!;
      expect(replaced, isNot(celeste));
      expect(File.fromUri(replaced).readAsBytesSync(), _image(2));
      expect(cache.listSync().map((file) => file.path), [
        replaced.toFilePath(),
      ]);
    });

    test('unreadable or invalid artwork leaves the placeholder', () async {
      final container = await _container(
        const Settings(gameFolders: ['/home/kiosk/Games']),
        library: _FakeLibrary(
          games: [_celeste, _hades],
          artwork: {_celeste.path: const [], _hades.path: 'GIF89a'.codeUnits},
        ),
      );

      expect(await container.read(gameArtworkProvider.future), isEmpty);
      expect(_artworkOf(container, 'games:${_celeste.path}'), isNull);
    });

    test('Settings reports the number of games found', () async {
      final container = await _container(
        const Settings(gameFolders: ['/home/kiosk/Games']),
        library: _FakeLibrary(games: [_celeste]),
      );
      await container.read(gameExecutablesProvider.future);

      final view = container.read(settingsViewProvider);
      expect(view.detectedGames, '1 game');
      expect(view.windowsGames, 'wine');
    });
  });

  group('folder panel', () {
    test(
      'an added application opens its editor; pickers come back to it',
      () async {
        final container = await _container(const Settings());
        final panel = container.read(gameFoldersPanelProvider.notifier);

        panel.edit('manual-x');
        expect(panel.move(1), isTrue);
        expect(
          container.read(gameFoldersPanelProvider),
          const ApplicationEditor('manual-x', 1),
        );

        panel.browseFor(FolderPicker.applicationImage);
        await Future<void>.delayed(Duration.zero);
        final browser =
            container.read(gameFoldersPanelProvider)! as GameFolderBrowser;
        expect(browser.picker, FolderPicker.applicationImage);

        panel.back();
        expect(
          container.read(gameFoldersPanelProvider),
          ApplicationEditor('manual-x', ApplicationField.image.index),
        );
        panel.back();
        expect(
          container.read(gameFoldersPanelProvider),
          const GameFoldersList(0, FolderPicker.application),
        );
      },
    );

    test('browses from the roots and comes back up the way it went', () async {
      final container = await _container(const Settings());
      final panel = container.read(gameFoldersPanelProvider.notifier);

      panel.show();
      await panel.browse(null);
      final roots =
          container.read(gameFoldersPanelProvider)! as GameFolderBrowser;
      expect(roots.atRoots, isTrue);
      expect(roots.selectedFolder, '/home/kiosk');

      await panel.browse('/home/kiosk');
      expect(panel.move(1), isTrue);
      final home =
          container.read(gameFoldersPanelProvider)! as GameFolderBrowser;
      expect(home.selectedFolder, '/home/kiosk/Games');

      await panel.browse('/home/kiosk/Games');
      final games =
          container.read(gameFoldersPanelProvider)! as GameFolderBrowser;
      // Row 0 adds the folder being shown.
      expect(games.selected, 0);
      expect(games.selectedFolder, isNull);
      expect(games.rowCount(const []), 2);

      // B lands back on the folder just left, one level up…
      panel.back();
      await pumpEventQueue();
      final up = container.read(gameFoldersPanelProvider)! as GameFolderBrowser;
      expect(up.path, '/home/kiosk');
      expect(up.selectedFolder, '/home/kiosk/Games');

      // …then on the roots, then on the folder list, then closes.
      panel.back();
      await pumpEventQueue();
      expect(
        (container.read(gameFoldersPanelProvider)! as GameFolderBrowser)
            .atRoots,
        isTrue,
      );
      panel.back();
      expect(container.read(gameFoldersPanelProvider), const GameFoldersList());
      panel.back();
      expect(container.read(gameFoldersPanelProvider), isNull);
    });

    test('an unreadable folder keeps the browser where it was', () async {
      final container = await _container(const Settings());
      final panel = container.read(gameFoldersPanelProvider.notifier);
      await panel.browse(null);
      final before = container.read(gameFoldersPanelProvider);

      await panel.browse('/root');

      expect(container.read(gameFoldersPanelProvider), before);
    });

    test('the cursor stops at both ends of the list', () async {
      final container = await _container(
        const Settings(gameFolders: ['/home/kiosk/Games']),
      );
      final panel = container.read(gameFoldersPanelProvider.notifier);
      panel.show();

      expect(panel.move(-1), isFalse);
      expect(panel.move(1), isTrue);
      expect(
        (container.read(gameFoldersPanelProvider)! as GameFoldersList)
            .selectedFolder(const ['/home/kiosk/Games']),
        '/home/kiosk/Games',
      );
      expect(panel.move(1), isFalse);
    });

    test('adding and removing folders is persisted once each', () async {
      final container = await _container(const Settings());
      final actions = container.read(settingsActionsProvider);

      await actions.addGameFolder('/home/kiosk/Games');
      await actions.addGameFolder('/home/kiosk/Games');
      await actions.addGameFolder('/media/kiosk/USB');
      expect(container.read(settingsProvider).gameFolders, [
        '/home/kiosk/Games',
        '/media/kiosk/USB',
      ]);
      final saved = await container.read(configLoaderProvider).load();
      expect(saved.settings.gameFolders, hasLength(2));

      await actions.removeGameFolder('/home/kiosk/Games');
      expect(container.read(settingsProvider).gameFolders, [
        '/media/kiosk/USB',
      ]);
    });
  });

  test('the controller adds a folder from Settings, then removes it', () async {
    final input = ManualInputService();
    await input.start([]);
    addTearDown(input.dispose);
    final container = await _container(
      const Settings(),
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(null),
        compositorWarningProvider.overrideWithValue(null),
      ],
    );
    final shell = container.read(shellControllerProvider.notifier);
    Future<void> press(List<NavKey> keys) async {
      for (final key in keys) {
        shell.navigate(key);
        await pumpEventQueue();
      }
    }

    // Saving writes config.toml for real: wait for the write to land.
    Future<void> saved(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await pumpEventQueue();
    }

    shell.openSettings();
    // Library is the second category; "Game folders" follows the sources.
    await press([NavKey.down, NavKey.right]);
    await press(List.filled(6, NavKey.down));
    await press([NavKey.a]);
    expect(container.read(gameFoldersPanelProvider), const GameFoldersList());

    // Add a folder… → /home/kiosk → Games → Use this folder.
    await press([NavKey.a, NavKey.a, NavKey.down, NavKey.a, NavKey.a]);
    await saved(() => container.read(settingsProvider).gameFolders.isNotEmpty);
    expect(container.read(settingsProvider).gameFolders, ['/home/kiosk/Games']);
    expect(container.read(gameFoldersPanelProvider), const GameFoldersList(1));

    // A on the folder row removes it; B closes the panel, B leaves the row.
    await press([NavKey.a]);
    await saved(() => container.read(settingsProvider).gameFolders.isEmpty);
    expect(container.read(settingsProvider).gameFolders, isEmpty);
    await press([NavKey.b]);
    expect(container.read(gameFoldersPanelProvider), isNull);
    expect(container.read(settingsNavProvider).onContent, isTrue);
  });
}
