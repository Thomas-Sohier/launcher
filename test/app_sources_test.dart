import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entries.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entry.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/flatpak_apps.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/steam_library.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/vdf/vdf.dart';

final _jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5, 6, 7]);
final _png = Uint8List.fromList([
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
]);

/// A fake file tree below a temporary directory: never the real `$HOME`.
class _Tree {
  _Tree() : root = Directory.systemTemp.createTempSync('app_sources_');

  final Directory root;

  String path(String relative) => p.join(root.path, relative);

  void write(String relative, Object content) {
    final file = File(path(relative))..createSync(recursive: true);
    content is String
        ? file.writeAsStringSync(content)
        : file.writeAsBytesSync(content as List<int>);
  }

  SourceEnvironment environment({
    List<String> desktops = const [],
    List<String>? dataDirs,
  }) => SourceEnvironment(
    home: path('home'),
    dataHome: path('home/.local/share'),
    dataDirs: dataDirs ?? [path('usr/share')],
    currentDesktops: desktops,
  );

  void dispose() => root.deleteSync(recursive: true);
}

String _acf(String appid, String name, {String? flags = '4', String? dir}) =>
    '''
"AppState"
{
\t"appid"\t\t"$appid"
\t"name"\t\t"$name"
${flags == null ? '' : '\t"StateFlags"\t\t"$flags"'}
\t"installdir"\t\t"${dir ?? name}"
}
''';

void main() {
  late _Tree tree;
  setUp(() => tree = _Tree());
  tearDown(() => tree.dispose());

  group('VDF parser', () {
    test('reads nested blocks, comments and bare words', () {
      final map = parseVdf('''
// comment
"Root" { "Key" "Value" // trailing
  child { other 12 }
}''');
      final root = vdfMap(map, 'Root')!;
      expect(vdfString(root, 'key'), 'Value');
      expect(vdfString(vdfMap(root, 'child')!, 'other'), '12');
    });

    test('decodes escapes in quoted strings', () {
      final map = parseVdf(r'"a" "C:\\Games\\\"Hi\"\tx"');
      expect(vdfString(map, 'a'), 'C:\\Games\\"Hi"\tx');
    });

    test('rejects truncated input', () {
      expect(() => parseVdf('"a" { "b" "c"'), throwsFormatException);
      expect(() => parseVdf('"a" "unterminated'), throwsFormatException);
      expect(() => parseVdf('"a"'), throwsFormatException);
    });
  });

  group('SteamLibrary', () {
    const steam = 'home/.local/share/Steam';

    test('reads every library, skips tools and incomplete manifests', () async {
      final second = tree.path('mnt/games');
      tree.write('$steam/steamapps/libraryfolders.vdf', '''
"libraryfolders"
{
\t"0" { "path" "${tree.path(steam).replaceAll(r'\', r'\\')}" "apps" { "220" "1" } }
\t"1" { "path" "${second.replaceAll(r'\', r'\\')}" }
}
''');
      tree.write(
        '$steam/steamapps/appmanifest_220.acf',
        _acf('220', 'Half-Life 2'),
      );
      tree.write(
        'mnt/games/steamapps/appmanifest_620.acf',
        _acf('620', 'Portal 2'),
      );
      // Tools and runtimes.
      tree.write(
        '$steam/steamapps/appmanifest_1493710.acf',
        _acf('1493710', 'Proton Experimental'),
      );
      tree.write(
        '$steam/steamapps/appmanifest_1628350.acf',
        _acf('1628350', 'Steam Linux Runtime 3.0 (sniper)'),
      );
      tree.write(
        '$steam/steamapps/appmanifest_228980.acf',
        _acf('228980', 'Steamworks Common Redistributables'),
      );
      tree.write(
        '$steam/steamapps/appmanifest_9999.acf',
        _acf('9999', 'Proton 9.0', dir: 'Proton 9.0'),
      );
      // Incomplete or downloading.
      tree.write(
        '$steam/steamapps/appmanifest_1.acf',
        '"AppState" { "appid" "1" }',
      );
      tree.write(
        '$steam/steamapps/appmanifest_2.acf',
        '"AppState" { "appid" "2" "name" "Half',
      );
      tree.write(
        '$steam/steamapps/appmanifest_3.acf',
        _acf('3', 'Downloading', flags: '1026'),
      );

      final apps = await SteamLibrary(tree.environment()).scan();

      expect(apps.map((a) => a.title), ['Half-Life 2', 'Portal 2']);
      final portal = apps.last;
      expect(portal.sourceId, '620');
      expect(portal.launchSpec.executable, 'steam');
      expect(portal.launchSpec.arguments, ['-silent', 'steam://rungameid/620']);
      expect(portal.launchSpec.steamAppId, 620);
    });

    test('old libraryfolders format and a missing index', () async {
      tree.write(
        '$steam/steamapps/libraryfolders.vdf',
        '"LibraryFolders" { "TimeNextStatsReport" "1" "1" "${tree.path('old').replaceAll(r'\', r'\\')}" }',
      );
      tree.write(
        'old/steamapps/appmanifest_7.acf',
        _acf('7', 'Old Library Game'),
      );
      expect(
        (await SteamLibrary(tree.environment()).scan()).single.title,
        'Old Library Game',
      );

      tree.write('$steam/steamapps/libraryfolders.vdf', 'garbage {{');
      expect(await SteamLibrary(tree.environment()).scan(), isEmpty);
    });

    test('no Steam installed is an empty list', () async {
      expect(await SteamLibrary(tree.environment()).scan(), isEmpty);
    });

    test('covers: both cache layouts, portrait before header', () async {
      tree.write('$steam/steamapps/appmanifest_10.acf', _acf('10', 'Nested'));
      tree.write('$steam/steamapps/appmanifest_20.acf', _acf('20', 'Flat'));
      tree.write(
        '$steam/steamapps/appmanifest_30.acf',
        _acf('30', 'HeaderOnly'),
      );
      tree.write('$steam/steamapps/appmanifest_40.acf', _acf('40', 'NoCover'));
      const cache = '$steam/appcache/librarycache';
      tree.write('$cache/10/library_600x900.jpg', _jpeg);
      tree.write('$cache/10/header.jpg', _png);
      tree.write('${cache}_x/ignored', _png);
      tree.write('$cache/20_library_600x900.jpg', _jpeg);
      tree.write('$cache/30/abcdef/header.jpg', _png);
      final library = SteamLibrary(tree.environment());
      final apps = {for (final a in await library.scan()) a.sourceId: a};

      expect((await library.artwork(apps['10']!))!.bytes, _jpeg);
      expect((await library.artwork(apps['20']!))!.bytes, _jpeg);
      expect((await library.artwork(apps['30']!))!.bytes, _png);
      expect(await library.artwork(apps['40']!), isNull);
    });
  });

  group('desktop files', () {
    test('NoDisplay, Hidden, Terminal, OnlyShowIn and NotShowIn', () {
      String entry(String extra) =>
          '[Desktop Entry]\nType=Application\nName=X\nExec=x\n$extra';
      expect(DesktopEntry.parse(entry('')), isNotNull);
      expect(DesktopEntry.parse(entry('NoDisplay=true')), isNull);
      expect(DesktopEntry.parse(entry('Hidden=true')), isNull);
      expect(DesktopEntry.parse(entry('Terminal=true')), isNull);
      expect(DesktopEntry.parse(entry('OnlyShowIn=KDE;GNOME;')), isNull);
      expect(
        DesktopEntry.parse(entry('OnlyShowIn=KDE;'), desktops: ['KDE']),
        isNotNull,
      );
      expect(
        DesktopEntry.parse(entry('NotShowIn=KDE;'), desktops: ['KDE']),
        isNull,
      );
      expect(
        DesktopEntry.parse(entry('NotShowIn=GNOME;'), desktops: ['KDE']),
        isNotNull,
      );
      expect(
        DesktopEntry.parse('[Desktop Entry]\nType=Link\nName=X\nExec=x'),
        isNull,
      );
      expect(DesktopEntry.parse('[Desktop Entry]\nName=X'), isNull);
    });

    test('Exec tokenisation: codes, quotes, escapes', () {
      expect(tokenizeExec('app %U'), ['app']);
      expect(tokenizeExec('app --f=%f %i %c %k x'), ['app', '--f=', 'x']);
      expect(tokenizeExec('app 100%%'), ['app', '100%']);
      expect(tokenizeExec(r'"/opt/My App/run" --name "a b" "q\"uote" ""'), [
        '/opt/My App/run',
        '--name',
        'a b',
        'q"uote',
        '',
      ]);
      expect(tokenizeExec(r'sh -c "echo \$HOME"'), ['sh', '-c', r'echo $HOME']);
      expect(tokenizeExec('  env  A=1   app  '), ['env', 'A=1', 'app']);
    });

    test(
      'DesktopEntries: dedupe, user override, Flatpak and Steam excluded',
      () async {
        String file(String name, String exec, [String extra = '']) =>
            '[Desktop Entry]\nType=Application\nName=$name\nExec=$exec\n$extra';
        tree.write(
          'home/.local/share/applications/b.desktop',
          file('B user', 'b-user'),
        );
        tree.write(
          'usr/share/applications/b.desktop',
          file('B system', 'b-system'),
        );
        tree.write(
          'usr/share/applications/a.desktop',
          file('A', '"/opt/a b/a" %U', 'Path=/opt'),
        );
        tree.write(
          'usr/share/applications/hidden.desktop',
          file('Hidden', 'h', 'NoDisplay=true'),
        );
        tree.write(
          'usr/share/applications/fp.desktop',
          file('Copy', 'flatpak run org.x.App'),
        );
        tree.write(
          'usr/share/applications/steam.desktop',
          file('Steam', '/usr/bin/steam %U'),
        );
        tree.write(
          'usr/share/applications/game.desktop',
          file('Game', 'steam steam://rungameid/10'),
        );
        tree.write('usr/share/applications/sub/c.desktop', file('C', 'c'));
        // A Flatpak export that is also in XDG_DATA_DIRS is not read here.
        tree.write(
          'var/lib/flatpak/exports/share/applications/org.x.App.desktop',
          file('Exported', 'flatpak run org.x.App'),
        );
        final env = tree.environment(
          dataDirs: [
            tree.path('usr/share'),
            tree.path('var/lib/flatpak/exports/share'),
          ],
        );

        final apps = await DesktopEntries(env).scan();

        expect(apps.map((a) => a.title), ['A', 'B user', 'C']);
        expect(apps.map((a) => a.sourceId), [
          'a.desktop',
          'b.desktop',
          'sub-c.desktop',
        ]);
        expect(apps.first.launchSpec.executable, '/opt/a b/a');
        expect(apps.first.launchSpec.arguments, isEmpty);
        expect(apps.first.launchSpec.cwd, '/opt');
      },
    );

    test('FlatpakApps: ids, argv, no Steam client, user over system', () async {
      String file(String name) =>
          '[Desktop Entry]\nType=Application\nName=$name\nExec=flatpak run --branch=stable x\nIcon=org.x.App\n';
      tree.write(
        'home/.local/share/flatpak/exports/share/applications/org.x.App.desktop',
        file('X user'),
      );
      tree.write(
        'home/.local/share/flatpak/exports/share/icons/hicolor/128x128/apps/org.x.App.png',
        _png,
      );
      tree.write(
        'home/.local/share/flatpak/exports/share/icons/hicolor/48x48/apps/org.x.App.png',
        _jpeg,
      );
      tree.write(
        'home/.local/share/flatpak/exports/share/applications/com.valvesoftware.Steam.desktop',
        file('Steam'),
      );
      final env = tree.environment();
      final apps = await FlatpakApps(env).scan();
      expect(apps.single.sourceId, 'org.x.App');
      expect(apps.single.launchSpec.executable, 'flatpak');
      expect(apps.single.launchSpec.arguments, ['run', 'org.x.App']);
      // Largest hicolor size wins.
      expect(
        (await FlatpakApps(env).artwork(apps.single)),
        isNull,
        reason: 'artwork needs a prior scan on the same instance',
      );
      final source = FlatpakApps(env);
      final scanned = await source.scan();
      expect((await source.artwork(scanned.single))!.bytes, _png);
    });

    test(
      'FlatpakApps follows symlinked .desktop exports and skips broken links',
      () async {
        final target = tree.path(
          'home/.local/share/flatpak/app/com.example.App/export/com.example.App.desktop',
        );
        tree.write(
          'home/.local/share/flatpak/app/com.example.App/export/com.example.App.desktop',
          '[Desktop Entry]\nType=Application\nName=Linked App\nExec=flatpak run com.example.App\n',
        );
        final exportsDir = Directory(
          tree.path('home/.local/share/flatpak/exports/share/applications'),
        )..createSync(recursive: true);
        Link(
          p.join(exportsDir.path, 'com.example.App.desktop'),
        ).createSync(target);
        Link(
          p.join(exportsDir.path, 'com.example.Broken.desktop'),
        ).createSync(p.join(exportsDir.path, 'does-not-exist.desktop'));

        final apps = await FlatpakApps(tree.environment()).scan();
        expect(apps.map((a) => a.sourceId), ['com.example.App']);
        expect(apps.single.title, 'Linked App');
      },
      skip: Platform.isWindows,
    );

    test('icons: absolute path, theme size, pixmaps, none', () async {
      tree.write('abs/icon.png', _png);
      tree.write('usr/share/pixmaps/pix.png', _jpeg);
      tree.write('usr/share/icons/hicolor/scalable/apps/vec.svg', '<svg/>');
      final resolver = IconResolver([tree.path('usr/share')]);
      expect((await resolver.resolve(tree.path('abs/icon.png')))!.bytes, _png);
      expect((await resolver.resolve('pix'))!.bytes, _jpeg);
      expect(await resolver.resolve('vec'), isNull);
      expect(await resolver.resolve(null), isNull);
    });
  });

  group('catalogue', () {
    test('settings round-trip through TOML maps', () {
      final settings = Settings.fromMap(const {
        'source_steam': false,
        'source_flatpak': false,
        'source_desktop': true,
        'close_steam_after_game': false,
        'folder_sources': ['local', 'steam'],
      });
      expect(settings.sources.steam, isFalse);
      expect(settings.sources.desktop, isTrue);
      expect(settings.sources.closeSteamAfterGame, isFalse);
      expect(Settings.fromMap(settings.toMap()), settings);
      final defaults = Settings.fromMap(const {});
      expect(defaults.sources.steam && defaults.sources.flatpak, isTrue);
      expect(defaults.sources.desktop, isFalse);
      expect(defaults.sources.closeSteamAfterGame, isTrue);
    });

    test('tiles get namespaced ids, kinds and cached covers', () async {
      tree.write(
        'home/.local/share/Steam/steamapps/appmanifest_620.acf',
        _acf('620', 'Portal 2'),
      );
      tree.write(
        'home/.local/share/Steam/appcache/librarycache/620_library_600x900.jpg',
        _jpeg,
      );
      tree.write(
        'home/.local/share/flatpak/exports/share/applications/org.x.App.desktop',
        '[Desktop Entry]\nType=Application\nName=X\nExec=x\n',
      );
      tree.write(
        'usr/share/applications/term.desktop',
        '[Desktop Entry]\nType=Application\nName=Term\nExec=term\n',
      );
      final env = tree.environment();
      final container = ProviderContainer(
        overrides: [
          appSourcePortsProvider.overrideWithValue([
            SteamLibrary(env),
            FlatpakApps(env),
            DesktopEntries(env),
          ]),
          appSourceCacheRootProvider.overrideWithValue(tree.path('cache')),
          settingsProvider.overrideWith(
            (ref) => const Settings(sources: SourcesSettings(desktop: true)),
          ),
        ],
      );
      addTearDown(container.dispose);
      for (final kind in [
        CatalogSourceKind.steam,
        CatalogSourceKind.flatpak,
        CatalogSourceKind.desktop,
      ]) {
        await container.read(appSourceTilesProvider(kind).future);
      }

      final apps = container.read(appSourcesCatalogProvider);

      expect(apps.map((a) => a.id), [
        'steam:620',
        'flatpak:org.x.App',
        'desktop:term.desktop',
      ]);
      expect(apps.map((a) => a.source.kind), [
        CatalogSourceKind.steam,
        CatalogSourceKind.flatpak,
        CatalogSourceKind.desktop,
      ]);
      expect(apps.first.artwork, isNotNull);
      expect(File.fromUri(apps.first.artwork!).readAsBytesSync(), _jpeg);
      expect(apps[1].artwork, isNull);
      expect(apps.first.launchSpec.steamAppId, 620);
    });

    test('a disabled source lists nothing and the fallback is empty', () async {
      final container = ProviderContainer(
        overrides: [
          appSourcePortsProvider.overrideWithValue(const [
            UnsupportedAppSource(CatalogSourceKind.steam),
          ]),
          settingsProvider.overrideWith(
            (ref) => const Settings(sources: SourcesSettings(steam: false)),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(
        await container.read(
          appSourceTilesProvider(CatalogSourceKind.steam).future,
        ),
        isEmpty,
      );
      expect(
        await const UnsupportedAppSource(CatalogSourceKind.desktop).scan(),
        isEmpty,
      );
    });

    test('sources group into folders like local', () {
      CatalogApplication app(CatalogSourceKind kind, String id) =>
          CatalogApplicationAdapter(
            namespace: kind.name,
            sourceId: id,
            source: CatalogSource(kind: kind),
            title: id,
            launchSpec: const ApplicationLaunchSpec(executable: 'x'),
          );
      final nodes = CatalogOrganizer({'steam'}, (c) => c.label).organize([
        app(CatalogSourceKind.steam, '1'),
        app(CatalogSourceKind.steam, '2'),
        app(CatalogSourceKind.flatpak, 'f'),
      ]);
      expect(nodes.map((n) => n.id), ['folder:steam', 'flatpak:f']);
      expect((nodes.first as CatalogFolder).children, hasLength(2));
    });
  });
}
