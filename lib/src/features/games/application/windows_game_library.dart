// Windows game library: a game is an `.exe`, started directly from its own
// folder so it finds its data files.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/game_scanner.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

class WindowsGameLibrary extends FileSystemGameLibrary {
  WindowsGameLibrary({Map<String, String>? environment})
    : _environment = environment ?? Platform.environment;

  final Map<String, String> _environment;

  /// The user's profile folder, then every drive that answers.
  @override
  Future<List<String>> roots() async {
    final profile = _environment['USERPROFILE'];
    return [
      if (profile != null && await Directory(profile).exists()) profile,
      for (final letter in 'CDEFGHIJKLMNOPQRSTUVWXYZ'.split(''))
        if (await Directory('$letter:\\').exists()) '$letter:\\',
    ];
  }

  @override
  Future<bool> isGame(File file) async => isWindowsExecutable(file.path);

  @override
  ApplicationLaunchSpec launchSpec(GameExecutable game) =>
      ApplicationLaunchSpec(
        executable: game.path,
        cwd: p.windows.dirname(game.path),
      );

  @override
  String get windowsGamesLabel => 'Native';
}
