import 'package:flutter/foundation.dart';

/// A game found in one of the configured game folders: an `.exe`, a native
/// binary or script, or an `.app` bundle, depending on the platform.
@immutable
class GameExecutable {
  const GameExecutable({
    required this.path,
    required this.title,
    this.folder,
    this.directory,
  });

  /// Absolute path of the game; also the stable part of the catalogue id.
  final String path;

  /// Name shown on the tile: the game's folder when it holds a single
  /// executable, the executable's own name otherwise.
  final String title;

  /// The game's folder, kept only when it holds several executables so the
  /// tiles can still be told apart.
  final String? folder;

  /// Absolute path of the game's own folder (`Games/Celeste/` for
  /// `Games/Celeste/bin/Celeste.exe`), where its cover is looked for. Null
  /// when the game lies directly in a configured folder.
  final String? directory;

  @override
  bool operator ==(Object other) =>
      other is GameExecutable &&
      path == other.path &&
      title == other.title &&
      folder == other.folder &&
      directory == other.directory;

  @override
  int get hashCode => Object.hash(path, title, folder, directory);
}

/// A picture of a game, as image bytes (PNG, JPEG or WebP). Where it came
/// from — a cover next to the game, an icon inside it — stays the library's
/// business; caching it is the caller's.
@immutable
class GameArtwork {
  const GameArtwork(this.bytes);

  final Uint8List bytes;
}
