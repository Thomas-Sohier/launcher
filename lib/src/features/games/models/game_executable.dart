import 'package:flutter/foundation.dart';

/// A game found in one of the configured game folders: an `.exe`, a native
/// binary or script, or an `.app` bundle, depending on the platform.
@immutable
class GameExecutable {
  const GameExecutable({required this.path, required this.title, this.folder});

  /// Absolute path of the game; also the stable part of the catalogue id.
  final String path;

  /// Name shown on the tile: the game's folder when it holds a single
  /// executable, the executable's own name otherwise.
  final String title;

  /// The game's folder, kept only when it holds several executables so the
  /// tiles can still be told apart.
  final String? folder;

  @override
  bool operator ==(Object other) =>
      other is GameExecutable &&
      path == other.path &&
      title == other.title &&
      folder == other.folder;

  @override
  int get hashCode => Object.hash(path, title, folder);
}
