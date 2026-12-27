// Steam games installed on this machine, read offline:
//
//   <steam>/steamapps/libraryfolders.vdf   the libraries (one per drive)
//   <library>/steamapps/appmanifest_<appid>.acf   one per installed game
//   <steam>/appcache/librarycache/…        covers Steam already downloaded
//
// Nothing starts Steam here. A game starts with
// `steam -silent steam://rungameid/<appid>`, which launches the client only
// when needed; the appid travels in the launch spec so a compositor backend
// can recognise the game's window.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/games/application/file_system_game_library.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/shared/vdf/vdf.dart';

class SteamLibrary implements AppSourcePort {
  SteamLibrary(this.environment);

  final SourceEnvironment environment;

  /// What Steam installs next to games without being one.
  static const _toolIds = {228980, 1070560, 1391110, 1628350, 1493710, 2180100};
  static final _toolNames = RegExp(
    r'^(Proton\b|Steam Linux Runtime|Steamworks Common Redistributables|'
    r'Steam Controller Configs|SteamVR\b)',
    caseSensitive: false,
  );

  /// Where Steam keeps its data, first one that exists wins.
  List<String> get steamRoots => rootsOf(environment);

  static List<String> rootsOf(SourceEnvironment environment) => [
    p.join(environment.dataHome, 'Steam'),
    p.join(environment.home, '.steam', 'steam'),
  ];

  String? _root;

  @override
  CatalogSourceKind get kind => CatalogSourceKind.steam;

  @override
  Future<List<SourceApplication>> scan() async {
    String? root;
    for (final candidate in steamRoots) {
      if (await Directory(p.join(candidate, 'steamapps')).exists()) {
        root = candidate;
        break;
      }
    }
    _root = root;
    if (root == null) return const [];

    final applications = <String, SourceApplication>{};
    for (final library in await _libraries(root)) {
      final steamapps = Directory(p.join(library, 'steamapps'));
      final List<FileSystemEntity> files;
      try {
        files = await steamapps.list(followLinks: false).toList();
      } on FileSystemException {
        continue;
      }
      for (final file in files) {
        final name = p.basename(file.path);
        if (file is! File ||
            !name.startsWith('appmanifest_') ||
            !name.endsWith('.acf')) {
          continue;
        }
        final application = await _manifest(file);
        if (application != null) {
          applications.putIfAbsent(application.sourceId, () => application);
        }
      }
    }
    return applications.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  /// The Steam folder itself plus every library `libraryfolders.vdf` lists,
  /// in both formats (`"0" { "path" "…" }` and the old `"1" "…"`).
  Future<List<String>> _libraries(String root) async {
    final libraries = <String>[root];
    try {
      final text = await File(
        p.join(root, 'steamapps', 'libraryfolders.vdf'),
      ).readAsString();
      final folders = vdfMap(parseVdf(text), 'libraryfolders');
      for (final value in folders?.values ?? const <Object>[]) {
        final path = switch (value) {
          final VdfMap library => vdfString(library, 'path'),
          final String old => old,
          _ => null,
        };
        if (path != null && path.isNotEmpty && !libraries.contains(path)) {
          libraries.add(path);
        }
      }
    } on FileSystemException {
      // Only the default library.
    } on FormatException {
      // A damaged index still leaves the default library.
    }
    return libraries;
  }

  Future<SourceApplication?> _manifest(File file) async {
    final VdfMap state;
    try {
      final parsed = vdfMap(parseVdf(await file.readAsString()), 'AppState');
      if (parsed == null) return null;
      state = parsed;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
    final appId = int.tryParse(vdfString(state, 'appid') ?? '');
    final title = vdfString(state, 'name')?.trim();
    if (appId == null || title == null || title.isEmpty) return null;
    // Bit 4 = fully installed; a download in progress cannot start.
    final flags = int.tryParse(vdfString(state, 'StateFlags') ?? '');
    if (flags != null && flags & 4 == 0) return null;
    final installDir = vdfString(state, 'installdir') ?? '';
    if (_toolIds.contains(appId) ||
        _toolNames.hasMatch(title) ||
        _toolNames.hasMatch(installDir)) {
      return null;
    }
    return SourceApplication(
      sourceId: '$appId',
      title: title,
      launchSpec: ApplicationLaunchSpec(
        executable: 'steam',
        arguments: ['-silent', 'steam://rungameid/$appId'],
        steamAppId: appId,
      ),
    );
  }

  /// Covers Steam cached, portrait first. Two layouts exist depending on the
  /// client version: `librarycache/<id>/library_600x900.jpg` (also one level
  /// deeper, in a hash folder) and `librarycache/<id>_library_600x900.jpg`.
  @override
  Future<GameArtwork?> artwork(SourceApplication application) async {
    final root = _root;
    if (root == null) return null;
    final cache = p.join(root, 'appcache', 'librarycache');
    final id = application.sourceId;
    for (final name in const [
      'library_600x900.jpg',
      'library_600x900.png',
      'header.jpg',
    ]) {
      final candidates = [
        p.join(cache, id, name),
        p.join(cache, '${id}_$name'),
        ...await _nested(p.join(cache, id), name),
      ];
      for (final path in candidates) {
        final bytes = await FileSystemGameLibrary.readImage(path);
        if (bytes != null) return GameArtwork(bytes);
      }
    }
    return null;
  }

  Future<List<String>> _nested(String folder, String name) async {
    try {
      return [
        await for (final entity in Directory(folder).list(followLinks: false))
          if (entity is Directory) p.join(entity.path, name),
      ]..sort();
    } on FileSystemException {
      return const [];
    }
  }
}
