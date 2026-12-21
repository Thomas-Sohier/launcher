// Pure rules of the game-folder scan shared by every platform: which files
// are never games and what a tile is called. No I/O here; the file walk lives
// in [FileSystemGameLibrary], and what a game looks like on a given platform
// (an `.exe`, an ELF binary, an `.app` bundle) in its implementation.

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

/// Programs shipped next to games that are never the game itself:
/// installers, uninstallers, runtimes, crash reporters, anti-cheat services.
/// Matched against the lower-case name without its extension.
final _helper = RegExp(
  r'^(unins\d*|uninstall.*|setup.*|.*installer.*|.*redist.*|dxsetup|'
  r'dxwebsetup|dotnetfx.*|ndp\d+.*|oalinst|physx.*|.*crashhandler.*|'
  r'.*crashreport.*|.*crashpad_handler|.*prereqsetup.*|easyanticheat.*|'
  r'beservice.*|battleye.*|.*_be|unitycrashhandler.*|notification_helper|'
  r'vc_?runtime.*|quicksfv|7z.*|chrome-sandbox|restarter)$',
);

/// Folders holding only runtimes, libraries and installers; the scan does not
/// enter them.
const _skippedFolders = {
  '_commonredist',
  'commonredist',
  'redist',
  'redistributables',
  '_redist',
  'directx',
  'dotnet',
  'vcredist',
  'prerequisites',
  '__installer',
  'installer',
  'easyanticheat',
  'battleye',
  '__macosx',
  // Bundled Java runtimes and shared libraries ship many executables.
  'jre',
  'lib',
  'lib32',
  'lib64',
  // GOG's Linux installers keep their own scripts there, next to start.sh.
  'support',
  // Programs Wine puts in every prefix's Program Files.
  'internet explorer',
  'windows media player',
  'windows nt',
};

/// Dot-files and dot-folders stay out of both the scan and the browser.
bool isHidden(String path) => p.basename(path).startsWith('.');

/// An installer, uninstaller, runtime or crash reporter, whatever the platform.
bool isHelper(String path) =>
    _helper.hasMatch(p.basenameWithoutExtension(path).toLowerCase());

bool isSkippedFolder(String path) =>
    _skippedFolders.contains(p.basename(path).toLowerCase()) ||
    // A Wine prefix's system folder; games installed in the prefix live in
    // its Program Files, which stays scanned.
    (p.basename(path).toLowerCase() == 'windows' &&
        p.basename(p.dirname(path)).toLowerCase() == 'drive_c');

/// A Windows executable, by its name.
bool isWindowsExecutable(String path) =>
    p.extension(path).toLowerCase() == '.exe';

/// Names the games found under [root].
///
/// Each direct subfolder of [root] is one game, as in `Games/Hollow Knight/`:
/// a game with a single executable is named after its folder, a game with
/// several keeps each executable's own name and records the folder. An
/// executable lying directly in [root] is named after itself.
List<GameExecutable> gamesIn(String root, List<String> executables) {
  final byGame = <String?, List<String>>{};
  for (final path in executables) {
    final parts = p.split(p.relative(path, from: root));
    byGame
        .putIfAbsent(parts.length > 1 ? parts.first : null, () => [])
        .add(path);
  }
  return [
    for (final MapEntry(key: folder, value: paths) in byGame.entries)
      for (final path in paths)
        if (folder != null && paths.length == 1)
          GameExecutable(
            path: path,
            title: folder,
            directory: p.join(root, folder),
          )
        else
          GameExecutable(
            path: path,
            title: p.basenameWithoutExtension(path),
            folder: folder,
            directory: folder == null ? null : p.join(root, folder),
          ),
  ];
}

const _artworkExtensions = {'.png', '.jpg', '.jpeg', '.webp'};

/// Names a cover is saved under, best first: the usual names of front-end
/// launchers and media centres (`folder.jpg` is Windows' own).
const _coverNames = ['cover', 'poster', 'boxart', 'folder'];

/// How well the image [file] pictures [game]: lower is better, null when it
/// is not a cover at all. After the cover names come an image named like the
/// game or its executable (`Celeste.png`), then a plain `icon`.
int? artworkRank(String file, GameExecutable game) {
  if (!_artworkExtensions.contains(p.extension(file).toLowerCase())) {
    return null;
  }
  final name = p.basenameWithoutExtension(file).toLowerCase();
  final cover = _coverNames.indexOf(name);
  if (cover >= 0) return cover;
  if (name == game.title.toLowerCase() ||
      name == p.basenameWithoutExtension(game.path).toLowerCase()) {
    return _coverNames.length;
  }
  if (name == 'icon') return _coverNames.length + 1;
  return null;
}
