// What the platforms reading folders through `dart:io` share; see
// `game_library_port.dart`.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show protected;
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/games/application/file_browser_port.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/game_scanner.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Base for platforms whose file system is reachable through `dart:io`.
///
/// It owns the listing and the walk, which are the same everywhere; an
/// implementation declares its [roots], what a game looks like there
/// ([isGame], [isGameDirectory]) and how it starts one.
abstract class FileSystemGameLibrary
    implements GameLibraryPort, FileBrowserPort {
  const FileSystemGameLibrary();

  /// Whether [file] is a game this platform can start. Installers and other
  /// helpers are already filtered out by name.
  Future<bool> isGame(File file);

  /// Whether [file] can be added by hand as an application: by default what
  /// is a game here; a platform adds its own launcher files.
  Future<bool> isApplication(File file) => isGame(file);

  /// Whether [directory] is a game on its own, like a macOS `.app` bundle:
  /// it is listed and never entered.
  bool isGameDirectory(Directory directory) => false;

  /// The icon a game carries in its own files, tried when no cover lies in
  /// its folder: GOG's `support/icon.png`, the icon of an `.app` bundle…
  Future<Uint8List?> bundledArtwork(GameExecutable game) async => null;

  /// How deep the scan walks below a configured folder. Games keep their
  /// executable within a few levels (`Game/Binaries/Win64/Game.exe`); the
  /// bound keeps a folder picked too high from walking a whole drive.
  static const maxDepth = 6;

  /// Extensions the picture picker lists; whether an image really decodes is
  /// checked when it is displayed.
  static const imageExtensions = {'.png', '.jpg', '.jpeg', '.webp'};

  /// The browser's own roots by default.
  @override
  Future<List<String>> applicationRoots() => roots();

  @override
  Future<List<String>> subfolders(String folder, {bool hidden = false}) async {
    try {
      final folders = <String>[
        await for (final entity in Directory(folder).list(followLinks: false))
          if (entity is Directory && (hidden || !isHidden(entity.path)))
            entity.path,
      ];
      return folders..sort(_byName);
    } on FileSystemException catch (error) {
      Log.catalog.warning('cannot list $folder', error);
      throw GameLibraryException(error.osError?.message ?? error.message);
    }
  }

  @override
  Future<List<String>> images(String folder) => _files(
    folder,
    (file) async =>
        imageExtensions.contains(p.extension(file.path).toLowerCase()),
  );

  @override
  Future<List<String>> applications(String folder) =>
      _files(folder, isApplication);

  @override
  Future<List<String>> wireGuardConfigs(String folder) => _files(
    folder,
    (file) async => p.extension(file.path).toLowerCase() == '.conf',
  );

  /// The visible files of [folder] that satisfy [keep], sorted by name.
  Future<List<String>> _files(
    String folder,
    Future<bool> Function(File file) keep,
  ) async {
    try {
      final files = <String>[
        await for (final entity in Directory(folder).list(followLinks: false))
          if (entity is File && !isHidden(entity.path) && await keep(entity))
            entity.path,
      ];
      return files..sort(_byName);
    } on FileSystemException catch (error) {
      throw GameLibraryException(error.osError?.message ?? error.message);
    }
  }

  @override
  Future<List<GameExecutable>> scan(List<String> folders) =>
      findGames(folders, isGame);

  /// Nothing by default: the usual places differ on each platform.
  @override
  Future<List<GameExecutable>> suggestions() async => const [];

  /// The files under [folders] that satisfy [keep], as games.
  @protected
  Future<List<GameExecutable>> findGames(
    List<String> folders,
    Future<bool> Function(File file) keep,
  ) async {
    final games = <GameExecutable>[];
    final seen = <String>{};
    for (final folder in folders) {
      final found = <String>[];
      await _collect(Directory(folder), 0, found, keep);
      games.addAll(
        gamesIn(folder, found.where(seen.add).toList(growable: false)),
      );
    }
    return games
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  /// A cover saved in the game's folder or next to its executable
  /// (`cover.jpg`, `Celeste.png`, see [artworkRank]), else the icon it
  /// ships ([bundledArtwork]).
  @override
  Future<GameArtwork?> artwork(GameExecutable game) async {
    final folders = {?game.directory, p.dirname(game.path)}.toList();
    final candidates = <({int rank, int folder, String path})>[];
    for (final (index, folder) in folders.indexed) {
      try {
        await for (final entity in Directory(folder).list(followLinks: false)) {
          if (entity is Directory || isHidden(entity.path)) continue;
          final rank = artworkRank(entity.path, game);
          if (rank != null) {
            candidates.add((rank: rank, folder: index, path: entity.path));
          }
        }
      } on FileSystemException {
        continue;
      }
    }
    candidates.sort(
      (a, b) => a.rank != b.rank
          ? a.rank.compareTo(b.rank)
          : a.folder != b.folder
          ? a.folder.compareTo(b.folder)
          : a.path.compareTo(b.path),
    );
    for (final candidate in candidates) {
      final bytes = await readImage(candidate.path);
      if (bytes != null) return GameArtwork(bytes);
    }
    final bundled = await bundledArtwork(game);
    return bundled == null ? null : GameArtwork(bundled);
  }

  /// The bytes of the image at [path], or null when it is missing, too big or
  /// not an image the tiles can show.
  static Future<Uint8List?> readImage(String path) async {
    final file = File(path);
    try {
      if (await file.length() > maxArtworkBytes) return null;
      final bytes = await file.readAsBytes();
      return isDisplayableImage(bytes) ? bytes : null;
    } on FileSystemException {
      return null;
    }
  }

  /// Walks [directory] without following links, so a link back to a parent
  /// cannot loop. Unreadable folders are skipped: one locked subfolder must
  /// not hide every other game.
  Future<void> _collect(
    Directory directory,
    int depth,
    List<String> found,
    Future<bool> Function(File file) keep,
  ) async {
    final List<FileSystemEntity> entities;
    try {
      entities = await directory.list(followLinks: false).toList();
    } on FileSystemException {
      return;
    }
    for (final entity in entities) {
      if (isHidden(entity.path)) continue;
      switch (entity) {
        case File() when !isHelper(entity.path) && await keep(entity):
          found.add(entity.path);
        case Directory() when isGameDirectory(entity):
          if (!isHelper(entity.path)) found.add(entity.path);
        case Directory() when depth < maxDepth && !isSkippedFolder(entity.path):
          await _collect(entity, depth + 1, found, keep);
      }
    }
  }

  static int _byName(String a, String b) =>
      p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase());
}
