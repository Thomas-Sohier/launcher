// Contract of the local game library: the folders the player picks in
// Settings, the executables found in them and how one of them is started.
//
// Nothing above this layer knows how a platform lists its drives or runs a
// Windows executable: Settings, the catalogue and the shell talk to
// [GameLibraryPort] only. Each platform gets one file next to this one,
// selected in `providers/game_library_providers.dart`; see AGENTS.md
// §Portabilité.

import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/games/application/file_browser_port.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

/// A folder that could not be read, or a library this platform lacks.
class GameLibraryException extends FileBrowserException {
  const GameLibraryException(super.message);
}

abstract interface class GameLibraryPort {
  /// Every game found under [folders], sorted by title. What counts as a
  /// game is the platform's business: an `.exe`, a native binary, an `.app`.
  Future<List<GameExecutable>> scan(List<String> folders);

  /// Programs lying in the usual places of this platform (games, downloads,
  /// desktop), whatever the folders picked: what Settings › Applications
  /// offers to add. Sorted by title; empty rather than an error.
  Future<List<GameExecutable>> suggestions();

  /// How [game] is started on this platform.
  ApplicationLaunchSpec launchSpec(GameExecutable game);

  /// A picture of [game], or null when it ships none. A missing or unreadable
  /// image is not an error: the tile keeps its placeholder.
  Future<GameArtwork?> artwork(GameExecutable game);

  /// What runs Windows executables, shown in Settings: `Native`, a runner
  /// such as `wine`, or `Disabled` when they are not listed.
  String get windowsGamesLabel;
}

/// Fallback for platforms without a game library: Settings still opens, and
/// scanning reports why nothing can be found.
class UnsupportedGameLibrary implements GameLibraryPort {
  const UnsupportedGameLibrary();

  static const _unsupported = GameLibraryException(
    'Game folders are not supported on this platform',
  );

  @override
  Future<List<GameExecutable>> scan(List<String> folders) async =>
      throw _unsupported;

  @override
  Future<List<GameExecutable>> suggestions() async => const [];

  @override
  ApplicationLaunchSpec launchSpec(GameExecutable game) => throw _unsupported;

  @override
  Future<GameArtwork?> artwork(GameExecutable game) async => null;

  @override
  String get windowsGamesLabel => 'Unavailable';
}
