// Contract of the local game library: the folders the player picks in
// Settings, the executables found in them and how one of them is started.
//
// Nothing above this layer knows how a platform lists its drives or runs a
// Windows executable: Settings, the catalogue and the shell talk to
// [GameLibraryPort] only. Each platform gets one file next to this one,
// selected in `providers/game_library_providers.dart`; see AGENTS.md
// §Portabilité.

import 'package:switch_launcher/src/domain/launch_spec.dart';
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

  /// Starting points of the application picker: only the key places (the
  /// home folder and the file-system root on Linux).
  Future<List<String>> applicationRoots();

  /// Subfolders of [folder], sorted by name; dot-folders only with [hidden].
  Future<List<String>> subfolders(String folder, {bool hidden = false});

  /// Pictures directly inside [folder], sorted by name: the profile picture
  /// picker (Settings › Profile) browses the same places as the game folders,
  /// because a kiosk has no other file dialog.
  Future<List<String>> images(String folder);

  /// Files directly inside [folder] the launcher can start, sorted by name:
  /// the application picker (Settings › Applications). A `.exe` only counts
  /// when this platform runs them.
  Future<List<String>> applications(String folder);

  /// WireGuard configurations directly inside [folder], sorted by name: the
  /// file picker of Settings › Connections.
  Future<List<String>> wireGuardConfigs(String folder);

  /// Every game found under [folders], sorted by title. What counts as a
  /// game is the platform's business: an `.exe`, a native binary, an `.app`.
  Future<List<GameExecutable>> scan(List<String> folders);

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
/// browsing or scanning reports why nothing can be found.
class UnsupportedGameLibrary implements GameLibraryPort {
  const UnsupportedGameLibrary();

  static const _unsupported = GameLibraryException(
    'Game folders are not supported on this platform',
  );

  @override
  Future<List<String>> roots() async => throw _unsupported;

  @override
  Future<List<String>> applicationRoots() async => throw _unsupported;

  @override
  Future<List<String>> subfolders(String folder, {bool hidden = false}) async =>
      throw _unsupported;

  @override
  Future<List<String>> images(String folder) async => throw _unsupported;

  @override
  Future<List<String>> applications(String folder) async => throw _unsupported;

  @override
  Future<List<String>> wireGuardConfigs(String folder) async =>
      throw _unsupported;

  @override
  Future<List<GameExecutable>> scan(List<String> folders) async =>
      throw _unsupported;

  @override
  ApplicationLaunchSpec launchSpec(GameExecutable game) => throw _unsupported;

  @override
  Future<GameArtwork?> artwork(GameExecutable game) async => null;

  @override
  String get windowsGamesLabel => 'Unavailable';
}
