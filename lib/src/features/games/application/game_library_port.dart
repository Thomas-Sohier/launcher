// Contract of the local game library: the folders the player picks in
// Settings, the executables found in them and how one of them is started.
//
// Nothing above this layer knows how a platform lists its drives or runs a
// Windows executable: Settings, the catalogue and the shell talk to
// [GameLibraryPort] only. Each platform gets one file next to this one,
// selected in `providers/game_library_providers.dart`; see AGENTS.md
// §Portabilité.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/game_scanner.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

/// A folder that could not be read, or a library this platform lacks.
class GameLibraryException implements Exception {
  const GameLibraryException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class GameLibraryPort {
  /// Where the folder browser starts: the home folder, mounted drives…
  Future<List<String>> roots();

  /// Visible subfolders of [folder], sorted by name.
  Future<List<String>> subfolders(String folder);

  /// Every game found under [folders], sorted by title. What counts as a
  /// game is the platform's business: an `.exe`, a native binary, an `.app`.
  Future<List<GameExecutable>> scan(List<String> folders);

  /// How [game] is started on this platform.
  ApplicationLaunchSpec launchSpec(GameExecutable game);

  /// What runs Windows executables, shown in Settings: `Native`, a runner
  /// such as `wine`, or `Disabled` when they are not listed.
  String get windowsGamesLabel;
}

/// Base for platforms whose file system is reachable through `dart:io`.
///
/// It owns the listing and the walk, which are the same everywhere; an
/// implementation declares its [roots], what a game looks like there
/// ([isGame], [isGameDirectory]) and how it starts one.
abstract class FileSystemGameLibrary implements GameLibraryPort {
  const FileSystemGameLibrary();

  /// Whether [file] is a game this platform can start. Installers and other
  /// helpers are already filtered out by name.
  Future<bool> isGame(File file);

  /// Whether [directory] is a game on its own, like a macOS `.app` bundle:
  /// it is listed and never entered.
  bool isGameDirectory(Directory directory) => false;

  /// How deep the scan walks below a configured folder. Games keep their
  /// executable within a few levels (`Game/Binaries/Win64/Game.exe`); the
  /// bound keeps a folder picked too high from walking a whole drive.
  static const maxDepth = 6;

  @override
  Future<List<String>> subfolders(String folder) async {
    try {
      final folders = <String>[
        await for (final entity in Directory(folder).list(followLinks: false))
          if (entity is Directory && !isHidden(entity.path)) entity.path,
      ];
      return folders..sort(_byName);
    } on FileSystemException catch (error) {
      throw GameLibraryException(error.osError?.message ?? error.message);
    }
  }

  @override
  Future<List<GameExecutable>> scan(List<String> folders) async {
    final games = <GameExecutable>[];
    final seen = <String>{};
    for (final folder in folders) {
      final found = <String>[];
      await _collect(Directory(folder), 0, found);
      games.addAll(
        gamesIn(folder, found.where(seen.add).toList(growable: false)),
      );
    }
    return games
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  /// Walks [directory] without following links, so a link back to a parent
  /// cannot loop. Unreadable folders are skipped: one locked subfolder must
  /// not hide every other game.
  Future<void> _collect(
    Directory directory,
    int depth,
    List<String> found,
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
        case File() when !isHelper(entity.path) && await isGame(entity):
          found.add(entity.path);
        case Directory() when isGameDirectory(entity):
          if (!isHelper(entity.path)) found.add(entity.path);
        case Directory() when depth < maxDepth && !isSkippedFolder(entity.path):
          await _collect(entity, depth + 1, found);
      }
    }
  }

  static int _byName(String a, String b) =>
      p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase());
}

/// Fallback for platforms without a game library: Settings still opens, and
/// browsing or scanning reports why nothing can be found.
class UnsupportedGameLibrary implements GameLibraryPort {
  const UnsupportedGameLibrary();

  static const _unsupported = GameLibraryException(
    'Game folders are not supported on this platform',
  );

  @override
  Future<List<String>> roots() async => throw _unsupported;

  @override
  Future<List<String>> subfolders(String folder) async => throw _unsupported;

  @override
  Future<List<GameExecutable>> scan(List<String> folders) async =>
      throw _unsupported;

  @override
  ApplicationLaunchSpec launchSpec(GameExecutable game) => throw _unsupported;

  @override
  String get windowsGamesLabel => 'Unavailable';
}
