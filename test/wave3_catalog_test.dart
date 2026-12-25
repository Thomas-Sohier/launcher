import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/games/application/file_browser_port.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/linux_game_library.dart';
import 'package:switch_launcher/src/features/settings/models/application_schema.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/shared/assets/artwork_cache.dart';

void main() {
  group('CatalogSourceKind single-source metadata', () {
    test('manual and pcGame have distinct filter categories and labels', () {
      expect(CatalogSourceKind.manual.label, 'Local');
      expect(CatalogSourceKind.pcGame.label, 'PC games');
      expect(
        CatalogSourceKind.manual.filterCategory,
        CatalogFilterCategory.mine,
      );
      expect(
        CatalogSourceKind.pcGame.filterCategory,
        CatalogFilterCategory.pcGames,
      );
      expect(LibraryFilter.mine.label, 'My additions');
      expect(LibraryFilter.pcGames.label, 'PC games');
    });

    test('manual only allows enhancements for Windows targets', () {
      const linuxSpec = ApplicationLaunchSpec(executable: '/usr/bin/kodi');
      const exeSpec = ApplicationLaunchSpec(
        executable: 'umu-run',
        arguments: ['--flag', '/games/Prey.exe'],
      );
      const treeSpec = ApplicationLaunchSpec(
        executable: 'custom-runner',
        processTree: true,
      );

      expect(CatalogSourceKind.manual.supportsEnhancements(), isFalse);
      expect(CatalogSourceKind.manual.supportsEnhancements(linuxSpec), isFalse);
      expect(CatalogSourceKind.manual.supportsEnhancements(exeSpec), isTrue);
      expect(CatalogSourceKind.manual.supportsFsr4(exeSpec), isTrue);
      expect(CatalogSourceKind.manual.supportsEnhancements(treeSpec), isTrue);
      expect(CatalogSourceKind.pcGame.supportsEnhancements(), isTrue);
      expect(CatalogSourceKind.pcGame.supportsFsr4(), isTrue);
      expect(CatalogSourceKind.flatpak.supportsEnhancements(), isTrue);
      expect(CatalogSourceKind.flatpak.supportsFsr4(), isFalse);
      expect(CatalogSourceKind.emulation.supportsEnhancements(), isTrue);
      expect(CatalogSourceKind.emulation.supportsFsr4(), isFalse);
      expect(CatalogSourceKind.desktop.supportsEnhancements(), isFalse);
      expect(CatalogSourceKind.other.supportsEnhancements(), isFalse);
    });

    test('manualCatalogId keeps persisted local:<id> format', () {
      expect(manualCatalogId('retroarch'), 'local:retroarch');
    });
  });

  group('Windows .exe target detection', () {
    test('findWindowsExecutableArg finds .exe after prepended flags', () {
      expect(
        findWindowsExecutableArg(['--debug', '/games/Prey.EXE', '-dx12']),
        '/games/Prey.EXE',
      );
      expect(findWindowsExecutableArg(['--fullscreen', 'foo.sh']), isNull);
    });

    test('applicationFile finds .exe even when flags precede it', () {
      const entry = MenuEntry(
        id: 'prey',
        title: 'Prey',
        exec: 'umu-run',
        args: ['--flag', '/games/Prey.exe'],
      );
      expect(applicationFile(entry), '/games/Prey.exe');

      const native = MenuEntry(
        id: 'kodi',
        title: 'Kodi',
        exec: '/usr/bin/kodi',
        args: ['--standalone'],
      );
      expect(applicationFile(native), '/usr/bin/kodi');
    });
  });

  group('FileBrowserPort wiring', () {
    test('delegates when library implements FileBrowserPort', () {
      final linux = LinuxGameLibrary(environment: const {});
      final container = ProviderContainer(
        overrides: [gameLibraryPortProvider.overrideWithValue(linux)],
      );
      addTearDown(container.dispose);

      expect(container.read(fileBrowserPortProvider), same(linux));
    });

    test('falls back to UnsupportedFileBrowser otherwise', () {
      final container = ProviderContainer(
        overrides: [
          gameLibraryPortProvider.overrideWithValue(
            const UnsupportedGameLibrary(),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(fileBrowserPortProvider),
        isA<UnsupportedFileBrowser>(),
      );
    });
  });

  group('cacheAndPruneArtwork', () {
    late Directory tempDir;
    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('artwork_pipeline_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
    });

    test(
      'caches valid images, isolates errors, deduplicates, and prunes',
      () async {
        final png = Uint8List.fromList([
          0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4, //
        ]);
        final stale = File(p.join(tempDir.path, 'stale.img'))
          ..writeAsStringSync('old');

        final results = await cacheAndPruneArtwork<String>(
          tempDir.path,
          ['ok', 'same', 'invalid', 'throws', 'missing'],
          (item) async => switch (item) {
            'ok' || 'same' => png,
            'invalid' => Uint8List.fromList([1, 2, 3]),
            'throws' => throw const FileSystemException('boom'),
            _ => null,
          },
        );

        final byItem = {for (final (item, path) in results) item: path};
        expect(byItem['ok'], isNotNull);
        expect(byItem['same'], byItem['ok']);
        expect(byItem['invalid'], isNull);
        expect(byItem['throws'], isNull);
        expect(byItem['missing'], isNull);
        expect(stale.existsSync(), isFalse);
        expect(File(byItem['ok']!).existsSync(), isTrue);
      },
    );
  });
}
