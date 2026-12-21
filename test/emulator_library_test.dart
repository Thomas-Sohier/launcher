// Emulation source: emulator detection, ROM filtering, titles, argv and the
// catalogue tiles, with a temporary `$HOME` (nothing real is started).

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/emulated_system.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/emulator_library.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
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

  void touch(String relative) =>
      File(p.join(root.path, relative)).createSync(recursive: true);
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

  test('source_emulation defaults on and round-trips', () {
    expect(const Settings().emulationSource, isTrue);
    final off = const Settings().copyWith(emulationSource: false);
    expect(Settings.fromMap(off.toMap()).emulationSource, isFalse);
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

  test('cover downloaded once, then read from the cache', () async {
    roms();
    touch('home/$ryujinx');
    final png = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, //
    ]);
    final fetched = <Uri>[];
    EmulatorLibrary lib(CoverDownloader? download, {String cache = 'covers'}) =>
        EmulatorLibrary(
          SourceEnvironment(
            home: home,
            dataHome: p.join(home, '.local/share'),
            dataDirs: const [],
          ),
          download: download,
          coverCache: p.join(root.path, cache),
        );
    final first = lib((url) async {
      fetched.add(url);
      return png;
    });
    final apps = await first.scan();
    final mario = apps.firstWhere((a) => a.title == 'Mario Kart 8 Deluxe');
    expect((await first.artwork(mario))?.bytes, png);
    // No title id: never asked.
    expect(await first.artwork(apps.first), isNull);
    expect(fetched, hasLength(1));

    // Offline afterwards: the cached file still answers.
    expect((await lib(null).artwork(mario))?.bytes, png);
    // A download that is not an image is neither shown nor kept.
    final bad = lib((_) async => Uint8List.fromList([1, 2, 3]), cache: 'x');
    expect(await bad.artwork(mario), isNull);
    expect(Directory(p.join(root.path, 'x')).existsSync(), isFalse);
  });
}
