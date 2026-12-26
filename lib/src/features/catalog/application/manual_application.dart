// Applications added by hand from Settings › Applications: what a picked file
// becomes in `config.toml` (a `[[menu.entry]]`), without a shell.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entry.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Stable id of the entry added for [path]: its readable name, then the
/// FNV-1a hash of the whole path so two files with the same name stay apart.
String manualEntryId(String path) =>
    entryIdFor(p.basenameWithoutExtension(path), path);

/// The same for anything called [title] and told apart by [key].
String entryIdFor(String title, String key) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(key)) {
    hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
  }
  final name = title
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return 'manual-${name.isEmpty ? '' : '$name-'}${hash.toRadixString(16).padLeft(8, '0')}';
}

/// The entry that starts the file at [path]: a `.desktop` runs its `Exec`,
/// takes its `Name` and the image of its `Icon` found by [icons]; anything
/// else is started the way [library] starts a game (`[exe_runner, path]` for
/// a `.exe`) and is named after the file. [id] keeps the id of an entry whose
/// file is replaced, so favourites and history follow it. [readText] reads the
/// `.desktop` (the disk by default).
Future<MenuEntry> manualEntry(
  String path,
  GameLibraryPort library, {
  IconResolver? icons,
  String? id,
  Future<String> Function(String path)? readText,
}) async {
  id ??= manualEntryId(path);
  try {
    if (p.extension(path).toLowerCase() == '.desktop') {
      final text = await (readText ?? (path) => File(path).readAsString())(
        path,
      );
      final desktop = DesktopEntry.parse(text);
      if (desktop == null) {
        throw const GameLibraryException('Not a launchable desktop entry');
      }
      return MenuEntry(
        id: id,
        title: desktop.name,
        icon: await icons?.find(desktop.icon),
        exec: desktop.argv.first,
        args: desktop.argv.skip(1).toList(growable: false),
        cwd: desktop.path,
      );
    }
    final title = p.basenameWithoutExtension(path);
    final spec = library.launchSpec(GameExecutable(path: path, title: title));
    return MenuEntry(
      id: id,
      title: title,
      exec: spec.executable,
      args: spec.arguments,
      cwd: spec.cwd,
    );
  } on FileSystemException catch (error) {
    Log.catalog.warning('manual application unreadable: $path', error);
    throw _fileSystemError(error);
  }
}

GameLibraryException _fileSystemError(FileSystemException error) =>
    switch (error.osError?.errorCode) {
      2 => const GameLibraryException('File not found'),
      13 => const GameLibraryException('Permission denied'),
      _ => const GameLibraryException('Could not read file'),
    };

/// How [entry] is started. `config.toml` keeps its command only: when that is
/// what [library] uses for a `.exe`, the environment (Wine prefix, Proton) and
/// the way the process is followed come from there, as for a game it found.
ApplicationLaunchSpec manualLaunchSpec(
  MenuEntry entry,
  GameLibraryPort library,
) {
  final spec = entry.launchSpec;
  final path = findWindowsExecutableArg(entry.args);
  if (path == null) return spec;
  final game = library.launchSpec(
    GameExecutable(path: path, title: p.basenameWithoutExtension(path)),
  );
  if (game.executable != spec.executable) return spec;
  return ApplicationLaunchSpec(
    executable: spec.executable,
    arguments: spec.arguments,
    cwd: spec.cwd,
    fullscreen: spec.fullscreen,
    profile: spec.profile,
    guideAction: spec.guideAction,
    environment: game.environment,
    processTree: game.processTree,
  );
}
