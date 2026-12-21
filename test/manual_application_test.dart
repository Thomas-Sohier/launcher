import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/linux_game_library.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';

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
        LinuxGameLibrary(),
      );

      expect(entry.title, 'Cool App');
      expect(entry.exec, '/apps/Cool App.AppImage');
      expect(entry.args, isEmpty);
      expect(entry.cwd, '/apps');
      expect(entry.type, EntryType.native);
    });

    test('a script is named without its extension', () async {
      final entry = await manualEntry('/apps/start.sh', LinuxGameLibrary());

      expect([entry.title, entry.exec], ['start', '/apps/start.sh']);
    });

    test('a .exe goes through the runner, never a shell', () async {
      final entry = await manualEntry(
        '/apps/Doom.exe',
        LinuxGameLibrary(windowsRunner: 'wine'),
      );

      expect(entry.title, 'Doom');
      expect(entry.exec, 'wine');
      expect(entry.args, ['/apps/Doom.exe']);
      expect(entry.type, EntryType.x11);
    });

    test(
      'a .desktop gives its Name and its Exec, field codes dropped',
      () async {
        final file = File('${dir.path}/x.desktop')
          ..writeAsStringSync(
            '[Desktop Entry]\nType=Application\nName=Kodi Media\n'
            'Exec=kodi --fullscreen "a b" %U\nPath=/opt/kodi\n',
          );

        final entry = await manualEntry(file.path, LinuxGameLibrary());

        expect(entry.title, 'Kodi Media');
        expect(entry.exec, 'kodi');
        expect(entry.args, ['--fullscreen', 'a b']);
        expect(entry.cwd, '/opt/kodi');
      },
    );

    test('a .desktop that cannot be listed is refused', () {
      final file = File(
        '${dir.path}/x.desktop',
      )..writeAsStringSync('[Desktop Entry]\nName=X\nExec=x\nNoDisplay=true\n');

      expect(
        manualEntry(file.path, LinuxGameLibrary()),
        throwsA(isA<GameLibraryException>()),
      );
    });
  });

  test('adding then removing an application rewrites config.toml', () async {
    final loader = ConfigLoader(explicitPath: '${dir.path}/config.toml');
    final container = ProviderContainer(
      overrides: [
        configLoaderProvider.overrideWithValue(loader),
        gameLibraryPortProvider.overrideWithValue(LinuxGameLibrary()),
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
}
