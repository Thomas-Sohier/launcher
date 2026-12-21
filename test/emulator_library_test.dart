// Emulation source: emulator detection, ROM filtering, titles, argv and the
// catalogue tiles, with a temporary `$HOME` (nothing real is started).

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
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
}
