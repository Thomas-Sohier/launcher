import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/games/application/file_browser_port.dart';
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

/// An image header the tiles accept, tagged so tests can tell images apart.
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

/// An Apple icon file made of [layers] (`type`, data).
List<int> _icns(List<(String, List<int>)> layers) {
  final body = BytesBuilder();
  for (final (type, data) in layers) {
    body
      ..add(type.codeUnits)
      ..add(_uint32(data.length + 8))
      ..add(data);
  }
  return [
    ...'icns'.codeUnits,
    ..._uint32(body.length + 8),
    ...body.takeBytes(),
  ];
}

List<int> _uint32(int value) =>
    (ByteData(4)..setUint32(0, value)).buffer.asUint8List();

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
      expect(isHelper('/g/Prey/Restarter.exe'), isTrue);
    });

    test('a Wine prefix is scanned for its games only', () {
      expect(isSkippedFolder('/g/Zelda/drive_c/windows'), isTrue);
      expect(
        isSkippedFolder('/g/Zelda/drive_c/Program Files/Windows NT'),
        isTrue,
      );
      expect(isSkippedFolder('/g/Zelda/drive_c/Program Files'), isFalse);
      // A game's own folder named "windows" stays scanned.
      expect(isSkippedFolder('/g/Game/bin/windows'), isFalse);
    });

    test('a game with one executable is named after its folder', () {
      expect(gamesIn('/games', ['/games/Celeste/bin/Celeste.exe']), const [
        GameExecutable(
          path: '/games/Celeste/bin/Celeste.exe',
          title: 'Celeste',
          directory: '/games/Celeste',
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
            directory: '/games/Doom',
          ),
          GameExecutable(
            path: '/games/Doom/doom2.x86_64',
            title: 'doom2',
            folder: 'Doom',
            directory: '/games/Doom',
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

      expect(
        await WindowsGameLibrary(environment: const {}).subfolders(root.path),
        ['${root.path}/A', '${root.path}/b', '${root.path}/c'],
      );
    });

    test('hidden: true lists dot-folders too (Y in the browser)', () async {
      for (final name in ['a', '.local']) {
        Directory('${root.path}/$name').createSync();
      }

      expect(
        await WindowsGameLibrary(
          environment: const {},
        ).subfolders(root.path, hidden: true),
        ['${root.path}/.local', '${root.path}/a'],
      );
    });

    test('an unreadable folder is reported in the contract type', () {
      expect(
        WindowsGameLibrary(
          environment: const {},
        ).subfolders('${root.path}/gone'),
        throwsA(isA<GameLibraryException>()),
      );
    });
  });

  group('artwork', () {
    const celeste = GameExecutable(
      path: '/games/Celeste/bin/Celeste.exe',
      title: 'Celeste',
      directory: '/games/Celeste',
    );

    test('covers rank before an image named like the game, then icons', () {
      expect(artworkRank('/g/Cover.JPG', celeste), 0);
      expect(artworkRank('/g/folder.jpg', celeste), 3);
      expect(artworkRank('/g/celeste.webp', celeste), 4);
      expect(artworkRank('/g/icon.png', celeste), 5);
      expect(artworkRank('/g/screenshot.png', celeste), isNull);
      expect(artworkRank('/g/cover.txt', celeste), isNull);
    });

    test('the best cover wins, the game folder before the executable '
        'folder, and broken images are passed over', () async {
      _touch(root, 'Celeste/bin/Celeste.exe', 'MZ'.codeUnits);
      _touch(root, 'Celeste/bin/cover.png', _image(1));
      _touch(root, 'Celeste/cover.jpg', 'not an image'.codeUnits);
      _touch(root, 'Celeste/cover.png', _image(2));
      _touch(root, 'Celeste/folder.png', _image(3));
      final game = (await WindowsGameLibrary(
        environment: const {},
      ).scan([root.path])).single;

      final artwork = await WindowsGameLibrary(
        environment: const {},
      ).artwork(game);

      expect(artwork?.bytes, _image(2));
    });

    test('a game lying directly in a folder is pictured from there', () async {
      _touch(root, 'Doom.exe', 'MZ'.codeUnits);
      _touch(root, 'Doom.png', _image(1));
      final game = (await WindowsGameLibrary(
        environment: const {},
      ).scan([root.path])).single;

      expect(
        (await WindowsGameLibrary(environment: const {}).artwork(game))?.bytes,
        _image(1),
      );
    });

    test('no image means no artwork', () async {
      _touch(root, 'Doom/doom.exe', 'MZ'.codeUnits);
      final game = (await WindowsGameLibrary(
        environment: const {},
      ).scan([root.path])).single;

      expect(
        await WindowsGameLibrary(environment: const {}).artwork(game),
        isNull,
      );
    });

    test('Linux falls back on the icons GOG and Unity ship', () async {
      _executable(root, 'GOG Game/start.sh', '#!/bin/bash\n'.codeUnits);
      _touch(root, 'GOG Game/support/icon.png', _image(1));
      _executable(root, 'Unity/Unity.x86_64', _elf);
      _touch(root, 'Unity/Unity_Data/Resources/UnityPlayer.png', _image(2));
      _executable(root, 'Covered/start.sh', '#!/bin/bash\n'.codeUnits);
      _touch(root, 'Covered/support/icon.png', _image(3));
      _touch(root, 'Covered/cover.png', _image(4));
      final library = LinuxGameLibrary(environment: const {});
      final games = await library.scan([root.path]);

      expect(
        [for (final game in games) (await library.artwork(game))?.bytes],
        [_image(4), _image(1), _image(2)],
      );
    }, skip: _posix);

    test('an Apple icon gives its biggest PNG layer', () {
      final icns = Uint8List.fromList(
        _icns([
          ('TOC ', [0, 0, 0, 0]),
          ('ic07', _image(1)),
          ('ic09', [..._image(2), 0, 0, 0]),
          ('it32', List.filled(64, 0)),
        ]),
      );

      expect(pngFromIcns(icns), [..._image(2), 0, 0, 0]);
      expect(pngFromIcns(Uint8List.fromList(_image(1))), isNull);
      expect(
        pngFromIcns(
          Uint8List.fromList(
            _icns([
              ('it32', [0]),
            ]),
          ),
        ),
        isNull,
      );
    });

    test('macOS reads the icon named in Info.plist, else any .icns', () async {
      _touch(
        root,
        'Celeste.app/Contents/Info.plist',
        '''
<plist><dict>
  <key>CFBundleIconFile</key>
  <string>PlayerIcon</string>
</dict></plist>'''
            .codeUnits,
      );
      _touch(
        root,
        'Celeste.app/Contents/Resources/Other.icns',
        _icns([('ic07', _image(1))]),
      );
      _touch(
        root,
        'Celeste.app/Contents/Resources/PlayerIcon.icns',
        _icns([('ic07', _image(2))]),
      );
      // Binary property list: the fallback finds the only icon.
      _touch(root, 'Hades.app/Contents/Info.plist', 'bplist00'.codeUnits);
      _touch(
        root,
        'Hades.app/Contents/Resources/Hades.icns',
        _icns([('ic08', _image(3))]),
      );
      final library = MacOsGameLibrary(environment: const {});
      final games = await library.scan([root.path]);

      expect(
        [for (final game in games) (await library.artwork(game))?.bytes],
        [_image(2), _image(3)],
      );
    });

    test('unsupported platforms have no artwork', () async {
      expect(await const UnsupportedGameLibrary().artwork(celeste), isNull);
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

      final games = await LinuxGameLibrary(
        environment: const {},
      ).scan([root.path]);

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
        environment: const {},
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

        final games = await LinuxGameLibrary(environment: const {}).scan([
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

    test(
      'the application picker lists launchers and executables only',
      () async {
        _executable(root, 'tool.sh', '#!/bin/sh\n'.codeUnits);
        _executable(root, 'App.AppImage', _elf);
        _executable(root, 'native', _elf);
        _touch(root, 'Menu.DESKTOP', '[Desktop Entry]'.codeUnits);
        _touch(root, 'notes.txt', 'hi'.codeUnits);
        _touch(root, 'plain.sh', 'not executable'.codeUnits);
        _touch(root, 'Doom.exe', 'MZ'.codeUnits);
        _executable(root, '.hidden.sh', '#!/bin/sh\n'.codeUnits);
        _executable(root, 'sub/inner.sh', '#!/bin/sh\n'.codeUnits);

        final names = (await LinuxGameLibrary(
          environment: const {},
        ).applications(root.path)).map((path) => path.split('/').last);
        final withRunner = (await LinuxGameLibrary(
          windowsRunner: 'wine',
          environment: const {},
        ).applications(root.path)).map((path) => path.split('/').last);

        expect(names, ['App.AppImage', 'Menu.DESKTOP', 'native', 'tool.sh']);
        expect(withRunner, contains('Doom.exe'));
      },
      skip: _posix,
    );

    test('suggestions: .exe and AppImages of the usual places', () async {
      final home = Directory.systemTemp.createTempSync('suggestions');
      addTearDown(() => home.deleteSync(recursive: true));
      Directory('${home.path}/.config').createSync();
      File(
        '${home.path}/.config/user-dirs.dirs',
      ).writeAsStringSync('XDG_DOWNLOAD_DIR="\$HOME/Téléchargements"\n');
      _touch(home, 'Games/Prey/Binaries/Prey.exe');
      _touch(home, 'Games/Prey/Setup.exe');
      _touch(home, 'Games/umu/Prey/drive_c/windows/notepad.exe');
      _executable(home, 'Games/Celeste/Celeste', _elf);
      _executable(home, 'Téléchargements/Tool.AppImage', _elf);
      _touch(home, 'Téléchargements/NotRunnable.AppImage', _elf);
      _executable(home, 'Desktop/Other.AppImage', _elf);
      _touch(home, 'Documents/Hidden.exe');

      Future<List<String>> titles(String runner) async => [
        for (final game in await LinuxGameLibrary(
          windowsRunner: runner,
          environment: {'HOME': home.path},
        ).suggestions())
          game.title,
      ];

      expect(await titles('wine'), ['Other', 'Prey', 'Tool']);
      expect(await titles(''), ['Other', 'Tool']);
      expect(
        await LinuxGameLibrary(environment: const {}).suggestions(),
        isEmpty,
      );
    }, skip: Platform.isWindows);

    test('a native game runs itself, from its folder', () {
      final spec = LinuxGameLibrary(environment: const {}).launchSpec(
        const GameExecutable(path: '/games/Celeste/Celeste', title: 'C'),
      );

      expect(spec.executable, '/games/Celeste/Celeste');
      expect(spec.arguments, isEmpty);
      expect(spec.cwd, '/games/Celeste');
      expect(spec.profile, AppProfile.pausable);
    });

    test('a Windows game runs through the runner, from its folder', () {
      final library = LinuxGameLibrary(
        windowsRunner: 'umu-run',
        environment: const {},
      );
      final spec = library.launchSpec(
        const GameExecutable(path: '/games/Doom/doom.exe', title: 'D'),
      );

      expect(spec.executable, 'umu-run');
      expect(spec.arguments, ['/games/Doom/doom.exe']);
      expect(spec.cwd, '/games/Doom');
      expect(spec.processTree, isTrue);
      expect(library.windowsGamesLabel, 'umu-run');
      expect(
        LinuxGameLibrary(environment: const {}).windowsGamesLabel,
        'Disabled',
      );
    });

    test('umu-run gets a prefix per game, and GE-Proton', () {
      const game = GameExecutable(
        path: '/games/Prey/Binaries/Release/Prey.exe',
        title: 'Prey',
        directory: '/games/Prey',
      );
      final spec = LinuxGameLibrary(
        windowsRunner: '/usr/bin/umu-run',
        environment: {'HOME': '/home/u'},
      ).launchSpec(game);

      expect(spec.environment, {
        'WINEPREFIX': '/home/u/Games/umu/Prey',
        'GAMEID': 'umu-default',
        'PROTONPATH': 'GE-Proton',
      });
      // A Proton chosen by the user wins.
      expect(
        LinuxGameLibrary(
          windowsRunner: 'umu-run',
          environment: {'HOME': '/home/u', 'PROTONPATH': '/opt/proton'},
        ).launchSpec(game).environment,
        {'WINEPREFIX': '/home/u/Games/umu/Prey', 'GAMEID': 'umu-default'},
      );
      // Plain wine is left alone.
      expect(
        LinuxGameLibrary(
          windowsRunner: 'wine',
          environment: const {},
        ).launchSpec(game).environment,
        isEmpty,
      );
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
      // The application picker keeps only the key places.
      expect(await library.applicationRoots(), [home.path, '/']);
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

      final games = await WindowsGameLibrary(
        environment: const {},
      ).scan([root.path]);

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

      final games = await MacOsGameLibrary(
        environment: const {},
      ).scan([root.path]);

      expect(games, [
        GameExecutable(path: '${root.path}/Celeste.app', title: 'Celeste'),
        GameExecutable(
          path: '${root.path}/Hades/Hades.app',
          title: 'Hades',
          directory: '${root.path}/Hades',
        ),
      ]);
    });

    test('opens the bundle and waits for it to quit', () {
      final spec = MacOsGameLibrary(environment: const {}).launchSpec(
        const GameExecutable(path: '/Applications/Celeste.app', title: 'C'),
      );

      expect(spec.executable, 'open');
      expect(spec.arguments, ['-W', '-n', '/Applications/Celeste.app']);
    });
  });

  test('unsupported platforms fail with a readable reason', () {
    const library = UnsupportedGameLibrary();
    const browser = UnsupportedFileBrowser();

    expect(browser.roots(), throwsA(isA<FileBrowserException>()));
    expect(library.scan(['/games']), throwsA(isA<GameLibraryException>()));
    expect(
      browser.applications('/games'),
      throwsA(isA<FileBrowserException>()),
    );
    expect(library.windowsGamesLabel, 'Unavailable');
  });
}
