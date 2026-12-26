// Linux game library: native games are executable files — ELF binaries
// (`Game.x86_64` from Unity or Godot, `.AppImage`, extension-less builds) or
// launch scripts (`start.sh` in GOG installs) — started directly from their
// own folder. Windows executables are listed only when a Wine-compatible
// runner is set in `exe_runner`.

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/games/application/file_system_game_library.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

class LinuxGameLibrary extends FileSystemGameLibrary {
  LinuxGameLibrary({
    this.windowsRunner = '',
    required Map<String, String> environment,
    List<String>? mountBases,
  }) : _environment = environment,
       _mountBases = mountBases;

  /// Runs a `.exe` (`wine`, `umu-run`…); argv is `[runner, game]`, never a
  /// shell. Empty: Windows executables are not games here.
  final String windowsRunner;

  final Map<String, String> _environment;
  final List<String>? _mountBases;

  /// Names a native game may carry. Anything else (`.so`, `.png`, `.pak`…) is
  /// skipped without being opened, which matters on exFAT/NTFS drives where
  /// every file looks executable.
  static const _nativeExtensions = {
    '',
    '.x86_64',
    '.x86',
    '.appimage',
    '.sh',
    '.bin',
  };

  /// Where removable drives and extra disks get mounted.
  List<String> get mountBases {
    final user = _environment['USER'];
    return _mountBases ??
        [
          if (user != null) ...['/media/$user', '/run/media/$user'],
          '/mnt',
        ];
  }

  /// The home folder, then every mounted drive, then the file system root.
  @override
  Future<List<String>> roots() async {
    final home = _environment['HOME'];
    return [
      if (home != null && await Directory(home).exists()) home,
      for (final base in mountBases)
        if (await Directory(base).exists())
          for (final drive in await subfolders(base)) drive,
      '/',
    ];
  }

  @override
  Future<List<String>> applicationRoots() async {
    final home = _environment['HOME'];
    return [if (home != null && await Directory(home).exists()) home, '/'];
  }

  @override
  Future<bool> isGame(File file) async {
    if (isWindowsExecutable(file.path)) return windowsRunner.isNotEmpty;
    if (!_nativeExtensions.contains(p.extension(file.path).toLowerCase())) {
      return false;
    }
    try {
      // Any execute bit: the launcher runs the file itself.
      if ((await file.stat()).mode & 0x49 == 0) return false;
      final head = await file
          .openRead(0, 4)
          .fold<List<int>>([], (bytes, chunk) => bytes..addAll(chunk));
      return _isElf(head) || _isScript(head);
    } on FileSystemException {
      return false;
    }
  }

  /// `.exe` files (with a runner) and AppImages of `~/Games`,
  /// `~/Applications`, the downloads and the desktop. Scripts and bare
  /// binaries are left to the file browser: a game folder is full of them.
  @override
  Future<List<GameExecutable>> suggestions() async {
    final home = _environment['HOME'];
    if (home == null || home.isEmpty) return const [];
    final folders = {
      p.join(home, 'Games'),
      p.join(home, 'Applications'),
      ...await _userFolders(home),
    }..remove(home);
    return findGames(
      folders.toList(growable: false),
      (file) async =>
          (isWindowsExecutable(file.path) ||
              p.extension(file.path).toLowerCase() == '.appimage') &&
          await isGame(file),
    );
  }

  /// Downloads and desktop, named in the user's language by
  /// `user-dirs.dirs` (`XDG_DOWNLOAD_DIR="$HOME/Téléchargements"`).
  Future<List<String>> _userFolders(String home) async {
    final config = _environment['XDG_CONFIG_HOME'];
    final file = File(
      p.join(
        config == null || config.isEmpty ? p.join(home, '.config') : config,
        'user-dirs.dirs',
      ),
    );
    var text = '';
    try {
      text = await file.readAsString();
    } on FileSystemException {
      // No xdg-user-dirs: the default names.
    }
    return [
      for (final (key, fallback) in const [
        ('XDG_DOWNLOAD_DIR', 'Downloads'),
        ('XDG_DESKTOP_DIR', 'Desktop'),
      ])
        switch (RegExp(
          '^$key="([^"]+)"',
          multiLine: true,
        ).firstMatch(text)?.group(1)) {
          final folder? => p.normalize(folder.replaceFirst(r'$HOME', home)),
          null => p.join(home, fallback),
        },
    ];
  }

  /// A `.desktop` launcher is an application on top of the games: its `Exec`
  /// is run, whatever the file's mode.
  @override
  Future<bool> isApplication(File file) async =>
      p.extension(file.path).toLowerCase() == '.desktop' || await isGame(file);

  static bool _isElf(List<int> head) =>
      head.length == 4 &&
      head[0] == 0x7f &&
      head[1] == 0x45 &&
      head[2] == 0x4c &&
      head[3] == 0x46;

  static bool _isScript(List<int> head) =>
      head.length >= 2 && head[0] == 0x23 && head[1] == 0x21;

  /// GOG installs keep their icon in `support/`, next to `start.sh`; Unity
  /// players read their window icon from the data folder named after the
  /// executable (`Game.x86_64` → `Game_Data/Resources/UnityPlayer.png`).
  @override
  Future<Uint8List?> bundledArtwork(GameExecutable game) async {
    final folder = p.dirname(game.path);
    final name = p.basenameWithoutExtension(game.path);
    for (final path in {
      p.join(game.directory ?? folder, 'support', 'icon.png'),
      p.join(folder, 'support', 'icon.png'),
      p.join(folder, '${name}_Data', 'Resources', 'UnityPlayer.png'),
    }) {
      final bytes = await FileSystemGameLibrary.readImage(path);
      if (bytes != null) return bytes;
    }
    return null;
  }

  @override
  ApplicationLaunchSpec launchSpec(GameExecutable game) =>
      isWindowsExecutable(game.path)
      ? ApplicationLaunchSpec(
          executable: windowsRunner,
          arguments: [game.path],
          cwd: p.dirname(game.path),
          environment: _umuEnvironment(game),
          // Proton's container gives the game its own session; a first
          // start also creates the Wine prefix, far longer than a native one.
          processTree: true,
        )
      : ApplicationLaunchSpec(executable: game.path, cwd: p.dirname(game.path));

  /// With `umu-run`, each game gets its own Wine prefix under
  /// `~/Games/umu/` and the latest GE-Proton, which umu downloads itself;
  /// a `PROTONPATH` already set in the environment wins.
  Map<String, String> _umuEnvironment(GameExecutable game) {
    if (p.basename(windowsRunner) != 'umu-run') return const {};
    final home = _environment['HOME'];
    final directory = game.directory;
    // Added by hand: its folder is often a build folder (`Release`) that two
    // games would share.
    final name = directory == null ? game.title : p.basename(directory);
    return {
      if (home != null) 'WINEPREFIX': p.join(home, 'Games', 'umu', name),
      'GAMEID': 'umu-default',
      if (!_environment.containsKey('PROTONPATH')) 'PROTONPATH': 'GE-Proton',
    };
  }

  @override
  String get windowsGamesLabel =>
      windowsRunner.isEmpty ? 'Disabled' : windowsRunner;
}
