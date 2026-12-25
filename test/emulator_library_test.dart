// Emulation source: emulator detection, ROM filtering, titles, argv and the
// catalogue tiles, with a temporary `$HOME` (nothing real is started).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entries.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/emulated_system.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/emulator_library.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/flatpak_apps.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

void main() {
  late Directory root;
  late String home;
  setUp(() {
    root = Directory.systemTemp.createTempSync('emulator_library_');
    home = p.join(root.path, 'home');
  });
  tearDown(() => root.deleteSync(recursive: true));

  File touch(String relative) =>
      File(p.join(root.path, relative))..createSync(recursive: true);
  void roms() {
    for (final name in [
      'Mario Kart 8 Deluxe [0100152000022000].nsp',
      'Zelda (EU) [01].XCI',
      'homebrew.nro',
      'metadata.txt',
      'systeminfo.txt',
    ]) {
      touch('home/Emulation/roms/switch/$name');
    }
  }

  const ryujinx = 'Applications/publish/Ryujinx.sh';
  EmulatorLibrary library({List<String> path = const []}) => EmulatorLibrary(
    SourceEnvironment(
      home: home,
      dataHome: p.join(home, '.local/share'),
      dataDirs: const [],
      executableDirs: path,
    ),
  );

  test(
    'lists ROMs with clean titles, ids and argv; skips stray files',
    () async {
      roms();
      touch('home/$ryujinx');

      final apps = await library().scan();

      expect(apps.map((a) => a.title), [
        'homebrew',
        'Mario Kart 8 Deluxe',
        'Zelda',
      ]);
      final mario = apps[1];
      expect(
        mario.sourceId,
        'switch:Mario Kart 8 Deluxe [0100152000022000].nsp',
      );
      expect(mario.launchSpec.executable, p.join(home, ryujinx));
      expect(mario.launchSpec.arguments, [
        p.join(
          home,
          'Emulation/roms/switch/Mario Kart 8 Deluxe [0100152000022000].nsp',
        ),
      ]);
      expect(mario.launchSpec.profile, AppProfile.pausable);
      // Without a downloader and nothing cached: no cover, no network.
      expect(await library().artwork(mario), isNull);
    },
  );

  test('no emulator, no tile; PATH then Flatpak are the fallbacks', () async {
    roms();
    expect(await library().scan(), isEmpty);

    touch(
      'home/.local/share/flatpak/exports/share/applications/org.ryujinx.Ryujinx.desktop',
    );
    var spec = (await library().scan()).first.launchSpec;
    expect(spec.executable, 'flatpak');
    expect(spec.arguments.take(2), ['run', 'org.ryujinx.Ryujinx']);
    expect(spec.arguments, hasLength(3));

    touch('bin/Ryujinx');
    spec = (await library(
      path: [p.join(root.path, 'bin')],
    ).scan()).first.launchSpec;
    expect(spec.executable, 'Ryujinx');
    expect(spec.arguments, hasLength(1));
  });

  test('tiles reach the Emulation folder row and filter', () async {
    roms();
    touch('home/$ryujinx');
    final container = ProviderContainer(
      overrides: [
        appSourcePortsProvider.overrideWithValue([library()]),
        appSourceCacheRootProvider.overrideWithValue(p.join(root.path, 'c')),
        settingsProvider.overrideWith((ref) => const Settings()),
      ],
    );
    addTearDown(container.dispose);
    await container.read(
      appSourceTilesProvider(CatalogSourceKind.emulation).future,
    );

    final apps = container.read(appSourcesCatalogProvider);

    expect(apps.first.id, startsWith('emulation:switch:'));
    expect(apps.every(LibraryFilter.emulation.matches), isTrue);
    final nodes = CatalogOrganizer({
      'emulation',
    }, (c) => c.label).organize(apps);
    expect(nodes.single.id, 'folder:emulation');
    expect((nodes.single as CatalogFolder).children, hasLength(3));
  });

  group('emulator launchers', () {
    const flatpakId = 'org.ryujinx.Ryujinx';

    void desktop(String file, String exec) =>
        touch('home/.local/share/applications/$file.desktop').writeAsStringSync(
          '[Desktop Entry]\nType=Application\nName=$file\nExec=$exec\n',
        );

    void flatpak() =>
        touch(
          'home/.local/share/flatpak/exports/share/applications/'
          '$flatpakId.desktop',
        ).writeAsStringSync(
          '[Desktop Entry]\nType=Application\nName=Ryujinx\nExec=run\n',
        );

    /// Ids of the whole catalogue, emulated games aside.
    Future<Set<String>> others([
      Settings settings = const Settings(
        sources: SourcesSettings(desktop: true),
      ),
    ]) async {
      final env = SourceEnvironment(
        home: home,
        dataHome: p.join(home, '.local/share'),
        dataDirs: const [],
      );
      final container = ProviderContainer(
        overrides: [
          appSourcePortsProvider.overrideWithValue([
            FlatpakApps(env),
            DesktopEntries(env),
            library(),
          ]),
          appSourceCacheRootProvider.overrideWithValue(p.join(root.path, 'c')),
          settingsProvider.overrideWith((ref) => settings),
        ],
      );
      addTearDown(container.dispose);
      for (final kind in installedSourceKinds) {
        await container.read(appSourceTilesProvider(kind).future);
      }
      return {
        for (final app in container.read(catalogApplicationsProvider))
          if (app.source.kind != CatalogSourceKind.emulation) app.id,
      };
    }

    test('hidden while its games are listed: script, EmuDeck, PATH', () async {
      roms();
      touch('home/$ryujinx');
      desktop('emudeck', '$home/Emulation/tools/launchers/ryujinx.sh %f');
      desktop('script', '$home/$ryujinx %f');
      desktop('env', 'env DOTNET_X=1 Ryujinx.sh %f');
      desktop('path', '/usr/bin/Ryujinx');
      expect(await others(), isEmpty);
    });

    test('the Flatpak is hidden too', () async {
      roms();
      flatpak();
      expect(await others(), isEmpty);
    });

    test('kept when the source is off or has no game', () async {
      touch('home/$ryujinx');
      flatpak();
      desktop('path', 'Ryujinx');
      const listed = {'flatpak:$flatpakId', 'desktop:path.desktop'};
      expect(await others(), listed);
      roms();
      expect(
        await others(
          const Settings(
            sources: SourcesSettings(desktop: true, emulation: false),
          ),
        ),
        listed,
      );
    });

    test('kept when every emulated game is removed from the list', () async {
      roms();
      touch('home/$ryujinx');
      desktop('path', 'Ryujinx');
      final games = await library().scan();
      expect(
        await others(
          Settings(
            sources: const SourcesSettings(desktop: true),
            home: HomeSettings(
              hiddenEntryIds: {
                for (final game in games) 'emulation:${game.sourceId}',
              },
            ),
          ),
        ),
        {'desktop:path.desktop'},
      );
    });

    test('look-alikes stay', () async {
      roms();
      touch('home/$ryujinx');
      desktop('manager', 'RyujinxSaveManager');
      desktop('other', '/opt/ryujinx-tools/run.sh Ryujinx');
      expect(await others(), {
        'desktop:manager.desktop',
        'desktop:other.desktop',
      });
    });
  });

  test('source_emulation defaults on and round-trips', () {
    expect(const Settings().sources.emulation, isTrue);
    const off = Settings(sources: SourcesSettings(emulation: false));
    expect(Settings.fromMap(off.toMap()).sources.emulation, isFalse);
  });

  test('Switch cover: title id of the base game, tinfoil.media', () {
    expect(
      switchCover('Mario Kart 8 Deluxe [0100152000022000].nsp').toString(),
      'https://tinfoil.media/ti/0100152000022000/512/512',
    );
    // Update of the same game: same cover.
    expect(
      switchCover('MK8 Update [0100152000022800][v1].nsp').toString(),
      'https://tinfoil.media/ti/0100152000022000/512/512',
    );
    expect(switchCover('homebrew.nro'), isNull);
  });

  test(
    'cover bytes stored once via URL-to-SHA-1 index, reused offline',
    () async {
      roms();
      touch('home/$ryujinx');
      final png = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, //
      ]);
      final expectedName = '${sha1.convert(png)}.img';
      final sharedArtworkRoot = p.join(root.path, 'cache');
      final sharedArtworkDir = p.join(
        sharedArtworkRoot,
        CatalogSourceKind.emulation.name,
      );
      final fetched = <Uri>[];
      EmulatorLibrary lib(
        CoverDownloader? download, {
        String cache = 'covers',
        String? artworkCache,
      }) => EmulatorLibrary(
        SourceEnvironment(
          home: home,
          dataHome: p.join(home, '.local/share'),
          dataDirs: const [],
        ),
        download: download,
        coverCache: p.join(root.path, cache),
        artworkCache: artworkCache ?? sharedArtworkDir,
      );

      // End-to-end through appSourceTilesProvider: only one `.img` file exists
      // on disk and the JSON index lives outside the pruned artwork directory.
      final first = lib((url) async {
        fetched.add(url);
        return png;
      });
      final container = ProviderContainer(
        overrides: [
          appSourcePortsProvider.overrideWithValue([first]),
          appSourceCacheRootProvider.overrideWithValue(sharedArtworkRoot),
          settingsProvider.overrideWith((ref) => const Settings()),
        ],
      );
      addTearDown(container.dispose);
      final tiles = await container.read(
        appSourceTilesProvider(CatalogSourceKind.emulation).future,
      );
      final mario = tiles
          .map((t) => t.application)
          .firstWhere((a) => a.title == 'Mario Kart 8 Deluxe');
      final marioTile = tiles.firstWhere(
        (t) => t.application.sourceId == mario.sourceId,
      );
      expect(marioTile.artwork, p.join(sharedArtworkDir, expectedName));
      expect(fetched, hasLength(1));

      // Exactly one `.img` file across both coverCache and shared artworkCache.
      final imgFiles = root
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.img'))
          .toList();
      expect(imgFiles.map((f) => f.path), [
        p.join(sharedArtworkDir, expectedName),
      ]);
      final indexFile = File(first.coverIndexPath);
      expect(indexFile.existsSync(), isTrue);
      expect(jsonDecode(indexFile.readAsStringSync()), {
        fetched.single.toString(): expectedName,
      });

      // No title id: never asked.
      final homebrew = tiles
          .map((t) => t.application)
          .firstWhere((a) => a.title == 'homebrew');
      expect(await first.artwork(homebrew), isNull);
      expect(fetched, hasLength(1));

      // Offline afterwards: the URL index resolves the shared `.img` file.
      final offlineContainer = ProviderContainer(
        overrides: [
          appSourcePortsProvider.overrideWithValue([lib(null)]),
          appSourceCacheRootProvider.overrideWithValue(sharedArtworkRoot),
          settingsProvider.overrideWith((ref) => const Settings()),
        ],
      );
      addTearDown(offlineContainer.dispose);
      final offlineTiles = await offlineContainer.read(
        appSourceTilesProvider(CatalogSourceKind.emulation).future,
      );
      expect(
        offlineTiles
            .firstWhere((t) => t.application.sourceId == mario.sourceId)
            .artwork,
        p.join(sharedArtworkDir, expectedName),
      );
      expect((await lib(null).artwork(mario))?.bytes, png);

      // A download that is not an image is neither shown nor kept.
      final bad = lib(
        (_) async => Uint8List.fromList([1, 2, 3]),
        cache: 'x',
        artworkCache: p.join(root.path, 'x', 'artwork'),
      );
      expect(await bad.artwork(mario), isNull);
      expect(Directory(p.join(root.path, 'x')).existsSync(), isFalse);
    },
  );

  test(
    'missing or pruned .img file returns null offline and re-downloads online',
    () async {
      roms();
      touch('home/$ryujinx');
      final png1 = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, //
      ]);
      final png2 = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 4, 5, 6, //
      ]);
      final coverCache = p.join(root.path, 'covers');
      final artworkCache = p.join(root.path, 'artwork');
      EmulatorLibrary lib(CoverDownloader? download) => EmulatorLibrary(
        SourceEnvironment(
          home: home,
          dataHome: p.join(home, '.local/share'),
          dataDirs: const [],
        ),
        download: download,
        coverCache: coverCache,
        artworkCache: artworkCache,
      );

      final apps = await lib(null).scan();
      final mario = apps.firstWhere((a) => a.title == 'Mario Kart 8 Deluxe');

      var calls = 0;
      final first = lib((_) async {
        calls++;
        return png1;
      });
      expect((await first.artwork(mario))?.bytes, png1);
      expect(calls, 1);

      // Simulate pruneArtworkCache deleting the `.img` file while index stays.
      final oldFile = File(p.join(artworkCache, '${sha1.convert(png1)}.img'));
      expect(oldFile.existsSync(), isTrue);
      oldFile.deleteSync();

      // Offline: returns null cleanly without throwing.
      expect(await lib(null).artwork(mario), isNull);

      // Online: re-downloads and updates the index to the new content hash.
      final second = lib((_) async {
        calls++;
        return png2;
      });
      expect((await second.artwork(mario))?.bytes, png2);
      expect(calls, 2);
      final newName = '${sha1.convert(png2)}.img';
      expect(File(p.join(artworkCache, newName)).existsSync(), isTrue);
      final index = jsonDecode(File(second.coverIndexPath).readAsStringSync());
      expect((index as Map).values, [newName]);
    },
  );

  test(
    'concurrent cover downloads preserve every entry in the index',
    () async {
      touch('home/$ryujinx');
      touch('home/Emulation/roms/switch/Game One [0100000000001000].nsp');
      touch('home/Emulation/roms/switch/Game Two [0100000000002000].nsp');
      final png1 = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 1, 1, //
      ]);
      final png2 = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 2, 2, 2, //
      ]);
      final lib = EmulatorLibrary(
        SourceEnvironment(
          home: home,
          dataHome: p.join(home, '.local/share'),
          dataDirs: const [],
        ),
        coverCache: p.join(root.path, 'covers'),
        artworkCache: p.join(root.path, 'artwork'),
        download: (url) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          return url.path.contains('0100000000001000') ? png1 : png2;
        },
      );
      final apps = await lib.scan();
      await Future.wait(apps.map(lib.artwork));

      final index =
          jsonDecode(File(lib.coverIndexPath).readAsStringSync())
              as Map<String, dynamic>;
      expect(index, {
        'https://tinfoil.media/ti/0100000000001000/512/512':
            '${sha1.convert(png1)}.img',
        'https://tinfoil.media/ti/0100000000002000/512/512':
            '${sha1.convert(png2)}.img',
      });
    },
  );
}
