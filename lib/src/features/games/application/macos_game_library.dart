// macOS game library: a game is an `.app` bundle, listed as one entry and
// never entered (its `Contents/` holds frameworks and helper binaries).
// `open -W` starts it through LaunchServices, as the Finder does, and waits
// for it to quit so the launcher can tell when the session ends.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

class MacOsGameLibrary extends FileSystemGameLibrary {
  MacOsGameLibrary({Map<String, String>? environment})
    : _environment = environment ?? Platform.environment;

  final Map<String, String> _environment;

  /// The home folder, the Applications folder, then every mounted volume.
  @override
  Future<List<String>> roots() async {
    final home = _environment['HOME'];
    return [
      if (home != null && await Directory(home).exists()) home,
      if (await Directory('/Applications').exists()) '/Applications',
      if (await Directory('/Volumes').exists()) ...await subfolders('/Volumes'),
    ];
  }

  @override
  Future<bool> isGame(File file) async => false;

  @override
  bool isGameDirectory(Directory directory) =>
      p.extension(directory.path).toLowerCase() == '.app';

  @override
  ApplicationLaunchSpec launchSpec(GameExecutable game) =>
      ApplicationLaunchSpec(
        executable: 'open',
        // -n: a new instance even if one is running, so -W waits for ours.
        arguments: ['-W', '-n', game.path],
        cwd: p.dirname(game.path),
      );

  @override
  String get windowsGamesLabel => 'Disabled';
}
