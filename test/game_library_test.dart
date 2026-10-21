import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/game_scanner.dart';
import 'package:switch_launcher/src/features/games/application/linux_game_library.dart';
import 'package:switch_launcher/src/features/games/application/macos_game_library.dart';
import 'package:switch_launcher/src/features/games/application/windows_game_library.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

const _elf = [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1, 0];

/// Creates [relative] under [root], with its parent folders.
File _touch(Directory root, String relative, [List<int> bytes = const []]) =>
    File('${root.path}/$relative')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);

/// A file the way a Linux game ships it: content plus the execute bit.
File _executable(Directory root, String relative, List<int> bytes) {
  final file = _touch(root, relative, bytes);
  Process.runSync('chmod', ['+x', file.path]);
  return file;
}

/// Execute bits need a POSIX file system.
final _posix = Platform.isWindows ? 'needs POSIX permissions' : false;

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('game_library_test');
    addTearDown(() => root.deleteSync(recursive: true));
  });

  group('shared rules', () {
    test('installers, runtimes and crash reporters are never games', () {
      for (final helper in [
        'unins000.exe',
        'Uninstall.exe',
        'uninstall-game.sh',
        'setup.exe',
        'vc_redist.x64.exe',
        'UnityCrashHandler64.exe',
        'CrashReportClient',
        'UE4PrereqSetup_x64.exe',
        'EasyAntiCheat_Setup.exe',
        'chrome-sandbox',
        'Uninstall.app',
      ]) {
        expect(isHelper('/g/$helper'), isTrue, reason: helper);
      }
      expect(isHelper('/g/Celeste.exe'), isFalse);
      expect(isHelper('/g/hollow_knight.x86_64'), isFalse);
      expect(isHelper('/g/start.sh'), isFalse);
    });

    test('a game with one executable is named after its folder', () {
      expect(gamesIn('/games', ['/games/Celeste/bin/Celeste.exe']), const [
        GameExecutable(
          path: '/games/Celeste/bin/Celeste.exe',
          title: 'Celeste',
        ),
      ]);
    });

    test('several executables keep their own names and their folder', () {
      expect(
        gamesIn('/games', [
          '/games/Doom/doom.x86_64',
          '/games/Doom/doom2.x86_64',
          '/games/Loose.app',
        ]),
        const [
          GameExecutable(
            path: '/games/Doom/doom.x86_64',
            title: 'doom',
            folder: 'Doom',
          ),
          GameExecutable(
            path: '/games/Doom/doom2.x86_64',
            title: 'doom2',
            folder: 'Doom',
          ),
          GameExecutable(path: '/games/Loose.app', title: 'Loose'),
        ],
      );
    });

    test('subfolders are sorted by name, hidden ones left out', () async {
      for (final name in ['b', 'A', '.hidden', 'c']) {
        Directory('${root.path}/$name').createSync();
      }
      _touch(root, 'file.exe');

      expect(await WindowsGameLibrary().subfolders(root.path), [
        '${root.path}/A',
        '${root.path}/b',
        '${root.path}/c',
      ]);
    });

    test('an unreadable folder is reported in the contract type', () {
      expect(
        WindowsGameLibrary().subfolders('${root.path}/gone'),
        throwsA(isA<GameLibraryException>()),
      );
    });
  });

  group('Linux', () {
    test('native games are executable ELF binaries and scripts', () async {
      _executable(root, 'Hollow Knight/hollow_knight.x86_64', _elf);
      _executable(root, 'Hollow Knight/UnityPlayer.so', _elf);
      _executable(root, 'Celeste/Celeste', _elf);
      _executable(root, 'Celeste/lib64/libSDL2.so', _elf);
      _executable(root, 'GOG Game/start.sh', '#!/bin/bash\n'.codeUnits);
      _executable(root, 'GOG Game/support/postinst.sh', '#!/bin/sh'.codeUnits);
      _executable(
        root,
        'GOG Game/uninstall-GOG Game.sh',
        '#!/bin/sh'.codeUnits,
      );
      _executable(root, 'Tool.AppImage', _elf);
      // Not executable, or executable but not a program (exFAT/NTFS
      // drives mark every file +x).
      _touch(root, 'Hades/Hades', _elf);
      _executable(root, 'Hades/readme', 'Hello'.codeUnits);
      _executable(root, 'Hades/Content/music.ogg', 'OggS'.codeUnits);
      // Windows games need a runner.
      _touch(root, 'Doom/doom.exe', 'MZ'.codeUnits);

      final games = await LinuxGameLibrary().scan([root.path]);

      expect(games.map((game) => game.title), [
        'Celeste',
        'GOG Game',
        'Hollow Knight',
        'Tool',
      ]);
    }, skip: _posix);

    test('Windows executables join in when a runner is set', () async {
      _touch(root, 'Doom/doom.exe', 'MZ'.codeUnits);

      final games = await LinuxGameLibrary(
        windowsRunner: 'wine',
      ).scan([root.path]);

      expect(games.single.title, 'Doom');
    }, skip: _posix);

    test(
      'the walk skips hidden and runtime folders, stops deep and never loops',
      () async {
        _executable(root, 'Celeste/Celeste', _elf);
        _executable(root, 'Celeste/jre/bin/java', _elf);
        _executable(root, '.cache/hidden', _elf);
        _executable(root, 'Deep/1/2/3/4/5/6/7/too_deep', _elf);
        Link('${root.path}/Celeste/loop').createSync(root.path);

        final games = await LinuxGameLibrary().scan([
          root.path,
          // Listed twice, through a nested folder: still one tile.
          '${root.path}/Celeste',
          // A drive that is not plugged in is skipped.
          '${root.path}/gone',
        ]);

        expect(games.single.path, '${root.path}/Celeste/Celeste');
      },
      skip: _posix,
    );

    test('a native game runs itself, from its folder', () {
      final spec = LinuxGameLibrary().launchSpec(
        const GameExecutable(path: '/games/Celeste/Celeste', title: 'C'),
      );

      expect(spec.executable, '/games/Celeste/Celeste');
      expect(spec.arguments, isEmpty);
      expect(spec.cwd, '/games/Celeste');
      expect(spec.type, EntryType.native);
      expect(spec.profile, AppProfile.pausable);
    });

    test('a Windows game runs through the runner, from its folder', () {
      final library = LinuxGameLibrary(windowsRunner: 'umu-run');
      final spec = library.launchSpec(
        const GameExecutable(path: '/games/Doom/doom.exe', title: 'D'),
      );

      expect(spec.executable, 'umu-run');
      expect(spec.arguments, ['/games/Doom/doom.exe']);
      expect(spec.cwd, '/games/Doom');
      expect(spec.type, EntryType.x11);
      expect(library.windowsGamesLabel, 'umu-run');
      expect(LinuxGameLibrary().windowsGamesLabel, 'Disabled');
    });

    test('roots are home, the mounted drives, then /', () async {
      final home = Directory('${root.path}/home')..createSync();
      final media = Directory('${root.path}/media')..createSync();
      Directory('${media.path}/USB').createSync();

      final library = LinuxGameLibrary(
        environment: {'HOME': home.path},
        mountBases: [media.path, '${root.path}/no-mnt'],
      );

      expect(await library.roots(), [home.path, '${media.path}/USB', '/']);
    });

    test('mount points follow the user', () {
      expect(LinuxGameLibrary(environment: {'USER': 'kiosk'}).mountBases, [
        '/media/kiosk',
        '/run/media/kiosk',
        '/mnt',
      ]);
    });
  });

  group('Windows', () {
    test('games are .exe files, helpers and redist folders left out', () async {
      _touch(root, 'Hollow Knight/hollow_knight.exe');
      _touch(root, 'Hollow Knight/unins000.exe');
      _touch(root, 'Celeste/Celeste.exe');
      _touch(root, 'Celeste/_CommonRedist/vcredist/vc_x64.exe');
      _touch(root, 'Celeste/Celeste.dll');

      final games = await WindowsGameLibrary().scan([root.path]);

      expect(games.map((game) => game.title), ['Celeste', 'Hollow Knight']);
    });

    test('starts the executable itself, from its folder', () {
      final library = WindowsGameLibrary(environment: const {});
      final spec = library.launchSpec(
        const GameExecutable(path: r'D:\Games\Celeste\Celeste.exe', title: 'C'),
      );

      expect(spec.executable, r'D:\Games\Celeste\Celeste.exe');
      expect(spec.arguments, isEmpty);
      expect(spec.cwd, r'D:\Games\Celeste');
      expect(library.windowsGamesLabel, 'Native');
    });
  });

  group('macOS', () {
    test('games are .app bundles, listed whole and never entered', () async {
      _touch(root, 'Celeste.app/Contents/MacOS/Celeste', _elf);
      _touch(root, 'Celeste.app/Contents/Frameworks/Helper.app/x');
      _touch(root, 'Hades/Hades.app/Contents/MacOS/Hades', _elf);
      _touch(root, 'Hades/Uninstall.app/Contents/MacOS/x');
      _touch(root, 'Doom/doom.exe');

      final games = await MacOsGameLibrary().scan([root.path]);

      expect(games, [
        GameExecutable(path: '${root.path}/Celeste.app', title: 'Celeste'),
        GameExecutable(path: '${root.path}/Hades/Hades.app', title: 'Hades'),
      ]);
    });

    test('opens the bundle and waits for it to quit', () {
      final spec = MacOsGameLibrary().launchSpec(
        const GameExecutable(path: '/Applications/Celeste.app', title: 'C'),
      );

      expect(spec.executable, 'open');
      expect(spec.arguments, ['-W', '-n', '/Applications/Celeste.app']);
    });
  });

  test('unsupported platforms fail with a readable reason', () {
    const library = UnsupportedGameLibrary();

    expect(library.roots(), throwsA(isA<GameLibraryException>()));
    expect(library.scan(['/games']), throwsA(isA<GameLibraryException>()));
    expect(library.windowsGamesLabel, 'Unavailable');
  });
}
