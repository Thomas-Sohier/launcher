import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entry.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/linux_game_library.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('manual_application_test');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  group('derivation', () {
    test('ids are stable, readable and tell two files of one name apart', () {
      expect(manualEntryId('/a/My Tool.sh'), manualEntryId('/a/My Tool.sh'));
      expect(manualEntryId('/a/My Tool.sh'), startsWith('manual-my-tool-'));
      expect(manualEntryId('/a/tool.sh'), isNot(manualEntryId('/b/tool.sh')));
    });

    test('a native file runs itself and is named after the file', () async {
      final entry = await manualEntry(
        '/apps/Cool App.AppImage',
        LinuxGameLibrary(environment: const {}),
      );

      expect(entry.title, 'Cool App');
      expect(entry.exec, '/apps/Cool App.AppImage');
      expect(entry.args, isEmpty);
      expect(entry.cwd, '/apps');
    });

    test('a script is named without its extension', () async {
      final entry = await manualEntry(
        '/apps/start.sh',
        LinuxGameLibrary(environment: const {}),
      );

      expect([entry.title, entry.exec], ['start', '/apps/start.sh']);
    });

    test('a .exe goes through the runner, never a shell', () async {
      final entry = await manualEntry(
        '/apps/Doom.exe',
        LinuxGameLibrary(windowsRunner: 'wine', environment: const {}),
      );

      expect(entry.title, 'Doom');
      expect(entry.exec, 'wine');
      expect(entry.args, ['/apps/Doom.exe']);
    });

    test('a .exe added by hand starts like a game that was found', () async {
      final library = LinuxGameLibrary(
        windowsRunner: '/usr/bin/umu-run',
        environment: const {'HOME': '/home/u'},
      );
      final entry = await manualEntry(
        '/games/Prey/x64/Release/Prey.exe',
        library,
      );
      // What survives config.toml.
      final reloaded = MenuEntry.fromMap(entry.toMap());

      final spec = manualLaunchSpec(reloaded, library);

      expect(spec.environment, {
        'WINEPREFIX': '/home/u/Games/umu/Prey',
        'GAMEID': 'umu-default',
        'PROTONPATH': 'GE-Proton',
      });
      expect(spec.processTree, isTrue);
      expect(spec.arguments, ['/games/Prey/x64/Release/Prey.exe']);
      expect(spec.cwd, '/games/Prey/x64/Release');
    });

    test(
      'a .exe with prepended flags still gets runner env and processTree',
      () {
        final library = LinuxGameLibrary(
          windowsRunner: '/usr/bin/umu-run',
          environment: const {'HOME': '/home/u'},
        );
        const entry = MenuEntry(
          id: 'prey',
          title: 'Prey',
          exec: '/usr/bin/umu-run',
          args: ['--some-flag', '/games/Prey/x64/Release/Prey.exe', '-dx12'],
        );

        final spec = manualLaunchSpec(entry, library);

        expect(spec.environment['GAMEID'], 'umu-default');
        expect(spec.environment['PROTONPATH'], 'GE-Proton');
        expect(spec.processTree, isTrue);
        expect(spec.arguments, entry.args);
      },
    );

    test('another runner or a native program keeps its own command', () {
      final library = LinuxGameLibrary(
        windowsRunner: 'umu-run',
        environment: const {'HOME': '/home/u'},
      );
      for (final entry in const [
        MenuEntry(id: 'a', title: 'A', exec: 'wine', args: ['/a.exe']),
        MenuEntry(id: 'b', title: 'B', exec: '/b.sh'),
      ]) {
        expect(manualLaunchSpec(entry, library), entry.launchSpec);
      }
    });

    test(
      'a .desktop gives its Name and its Exec, field codes dropped',
      () async {
        final file = File('${dir.path}/x.desktop')
          ..writeAsStringSync(
            '[Desktop Entry]\nType=Application\nName=Kodi Media\n'
            'Exec=kodi --fullscreen "a b" %U\nPath=/opt/kodi\n',
          );

        final entry = await manualEntry(
          file.path,
          LinuxGameLibrary(environment: const {}),
        );

        expect(entry.title, 'Kodi Media');
        expect(entry.exec, 'kodi');
        expect(entry.args, ['--fullscreen', 'a b']);
        expect(entry.cwd, '/opt/kodi');
      },
    );

    test('a .desktop brings the image of its Icon', () async {
      final icons = Directory('${dir.path}/share/icons/hicolor/128x128/apps')
        ..createSync(recursive: true);
      final png = File('${icons.path}/org.example.App.png')
        ..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final file = File('${dir.path}/x.desktop')
        ..writeAsStringSync(
          '[Desktop Entry]\nType=Application\nName=App\nExec=app\n'
          'Icon=org.example.App\n',
        );

      final entry = await manualEntry(
        file.path,
        LinuxGameLibrary(environment: const {}),
        icons: IconResolver(['${dir.path}/share']),
      );

      expect(entry.icon, png.path);
      // No resolver, or an icon nowhere: no image.
      expect(
        (await manualEntry(
          file.path,
          LinuxGameLibrary(environment: const {}),
        )).icon,
        isNull,
      );
    });

    test('a .desktop is read through the injected reader', () async {
      final entry = await manualEntry(
        '/nowhere/x.desktop',
        LinuxGameLibrary(environment: const {}),
        readText: (_) async => '[Desktop Entry]\nName=X\nExec=x --a\n',
      );

      expect(entry.title, 'X');
      expect(entry.exec, 'x');
      expect(entry.args, ['--a']);
    });

    test('a .desktop that cannot be listed is refused', () {
      final file = File(
        '${dir.path}/x.desktop',
      )..writeAsStringSync('[Desktop Entry]\nName=X\nExec=x\nNoDisplay=true\n');

      expect(
        manualEntry(file.path, LinuxGameLibrary(environment: const {})),
        throwsA(isA<GameLibraryException>()),
      );
    });

    test(
      'FileSystemException is translated to GameLibraryException keys',
      () async {
        final lib = LinuxGameLibrary(environment: const {});

        await expectLater(
          manualEntry('${dir.path}/missing.desktop', lib),
          throwsA(
            isA<GameLibraryException>().having(
              (e) => e.message,
              'message',
              'File not found',
            ),
          ),
        );

        await expectLater(
          manualEntry(
            '/root/secret.desktop',
            lib,
            readText: (_) async => throw const FileSystemException(
              'Cannot open file',
              '/root/secret.desktop',
              OSError('Permission denied', 13),
            ),
          ),
          throwsA(
            isA<GameLibraryException>().having(
              (e) => e.message,
              'message',
              'Permission denied',
            ),
          ),
        );

        await expectLater(
          manualEntry(
            '/tmp/broken.desktop',
            lib,
            readText: (_) async => throw const FileSystemException(
              'I/O error',
              '/tmp/broken.desktop',
              OSError('Input/output error', 5),
            ),
          ),
          throwsA(
            isA<GameLibraryException>().having(
              (e) => e.message,
              'message',
              'Could not read file',
            ),
          ),
        );

        await expectLater(
          manualEntry(
            '/tmp/bad_utf8.desktop',
            lib,
            readText: (_) async =>
                throw const FileSystemException('Failed to decode data'),
          ),
          throwsA(
            isA<GameLibraryException>().having(
              (e) => e.message,
              'message',
              'Could not read file',
            ),
          ),
        );
      },
    );
  });

  test('a refused .desktop is explained in French', () async {
    final file = File('${dir.path}/x.desktop')
      ..writeAsStringSync('[Desktop Entry]\nName=X\nExec=x\nNoDisplay=true\n');
    final container = ProviderContainer(
      overrides: [
        stringsProvider.overrideWithValue(const AppStrings('fr')),
        gameLibraryPortProvider.overrideWithValue(
          LinuxGameLibrary(environment: const {}),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(settingsActionsProvider).addApplication(file.path);

    expect(
      container.read(toastProvider)?.message,
      'Impossible d’ajouter l’application : Entrée .desktop non lançable',
    );
  });

  test('adding then removing an application rewrites config.toml', () async {
    final loader = ConfigLoader(explicitPath: '${dir.path}/config.toml');
    final container = ProviderContainer(
      overrides: [
        configLoaderProvider.overrideWithValue(loader),
        gameLibraryPortProvider.overrideWithValue(
          LinuxGameLibrary(environment: const {}),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    final actions = container.read(settingsActionsProvider);
    final id = manualEntryId('/apps/start.sh');

    await actions.addApplication('/apps/start.sh');
    await actions.addApplication('/apps/start.sh'); // already there

    final added = (await loader.load()).allEntries;
    expect(added.map((entry) => entry.id), [id]);
    expect(added.single.exec, '/apps/start.sh');
    expect(container.read(configProvider).value!.entryById(id), isNotNull);

    await actions.removeApplication(id);

    expect((await loader.load()).allEntries, isEmpty);
    expect(container.read(configProvider).value!.allEntries, isEmpty);
  });

  test(
    'removing an application also clears its favourite and hidden ids',
    () async {
      final loader = ConfigLoader(explicitPath: '${dir.path}/config.toml');
      final container = ProviderContainer(
        overrides: [
          configLoaderProvider.overrideWithValue(loader),
          gameLibraryPortProvider.overrideWithValue(
            LinuxGameLibrary(environment: const {}),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      final actions = container.read(settingsActionsProvider);
      final id = manualEntryId('/apps/start.sh');
      final nodeId = 'local:$id';
      await actions.addApplication('/apps/start.sh');
      final before = container.read(configProvider).value!.settings;
      await container
          .read(configProvider.notifier)
          .saveSettings(
            before.copyWith(
              home: before.home.copyWith(
                favoriteEntries: [nodeId],
                hiddenEntryIds: {nodeId},
              ),
            ),
          );
      expect(
        container.read(configProvider).value!.settings.home.favoriteEntries,
        [nodeId],
      );

      await actions.removeApplication(id);

      final settings = (await loader.load()).settings;
      expect(settings.home.favoriteEntries, isEmpty);
      expect(settings.home.hiddenEntryIds, isEmpty);
    },
  );

  test('a hidden application, removed then added again, is listed', () async {
    final loader = ConfigLoader(explicitPath: '${dir.path}/config.toml');
    final container = ProviderContainer(
      overrides: [
        configLoaderProvider.overrideWithValue(loader),
        gameLibraryPortProvider.overrideWithValue(
          LinuxGameLibrary(environment: const {}),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    final actions = container.read(settingsActionsProvider);
    final id = manualEntryId('/apps/start.sh');
    List<String> listed() => [
      for (final app in container.read(catalogApplicationsProvider)) app.id,
    ];

    await actions.addApplication('/apps/start.sh');
    await actions.removeFromList('local:$id');
    expect(listed(), isNot(contains('local:$id')));

    await actions.removeApplication(id);
    await actions.addApplication('/apps/start.sh');

    expect(listed(), contains('local:$id'));
  });

  test('editing keeps the id: new file, options and image', () async {
    final loader = ConfigLoader(explicitPath: '${dir.path}/config.toml');
    final container = ProviderContainer(
      overrides: [
        configLoaderProvider.overrideWithValue(loader),
        gameLibraryPortProvider.overrideWithValue(
          LinuxGameLibrary(environment: const {}),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    final actions = container.read(settingsActionsProvider);
    final id = manualEntryId('/apps/start.sh');
    await actions.addApplication('/apps/start.sh');

    await actions.updateApplication(
      id,
      (e) => e.copyWith(
        profile: AppProfile.realtime,
        fullscreen: false,
        icon: '/img/a.png',
      ),
      'ok',
    );
    await actions.replaceApplicationFile(id, '/apps/other.sh');

    final entry = (await loader.load()).allEntries.single;
    expect(entry.id, id);
    expect([entry.title, entry.exec], ['other', '/apps/other.sh']);
    expect(entry.profile, AppProfile.realtime);
    expect(entry.fullscreen, isFalse);
    expect(entry.icon, '/img/a.png');

    await actions.updateApplication(
      id,
      (e) => e.copyWith(clearIcon: true),
      'ok',
    );
    expect((await loader.load()).allEntries.single.icon, isNull);
  });
}
