// Applications installed the classic way: `.desktop` files in
// `$XDG_DATA_HOME/applications` then `$XDG_DATA_DIRS/*/applications`.
//
// Not listed here, because another source or the launcher already owns them:
// Flatpak exports (`FlatpakApps`), Flatpak launchers copied elsewhere
// (`flatpak run …`), and Steam itself or its games (`steam://…`, so a Steam
// game exported as a shortcut is not shown twice).

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/desktop_entry.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

/// Shared walk over `.desktop` files; subclasses choose the directories, the
/// entries they keep and how one starts.
abstract class DesktopFileSource implements AppSourcePort {
  DesktopFileSource(this.environment);

  final SourceEnvironment environment;
  final Map<String, DesktopEntry> _entries = {};

  /// `applications` directories, most important first.
  List<String> get directories;

  /// Whether [entry], found as [fileId], is this source's business.
  bool accepts(String fileId, DesktopEntry entry);

  ApplicationLaunchSpec launchSpecFor(String fileId, DesktopEntry entry);

  /// The source id of the file named [fileId] (`org.x.App.desktop`).
  String sourceIdFor(String fileId) => fileId;

  @override
  Future<List<SourceApplication>> scan() async {
    _entries.clear();
    final applications = <SourceApplication>[];
    final seen = <String>{};
    for (final directory in directories) {
      await for (final (fileId, file) in _desktopFiles(Directory(directory))) {
        if (!seen.add(fileId)) continue; // a user file hides the system one
        final String text;
        try {
          text = await file.readAsString();
        } on FileSystemException {
          continue;
        } on FormatException {
          continue;
        }
        final entry = DesktopEntry.parse(
          text,
          desktops: environment.currentDesktops,
        );
        if (entry == null || !accepts(fileId, entry)) continue;
        final id = sourceIdFor(fileId);
        _entries[id] = entry;
        applications.add(
          SourceApplication(
            sourceId: id,
            title: entry.name,
            launchSpec: launchSpecFor(fileId, entry),
          ),
        );
      }
    }
    return applications
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  @override
  Future<GameArtwork?> artwork(SourceApplication application) async {
    final entry = _entries[application.sourceId];
    if (entry == null) return null;
    return IconResolver(environment.iconDataDirs).resolve(entry.icon);
  }

  /// `.desktop` files below [root] with their desktop file id: the relative
  /// path with `/` turned into `-`, as the spec asks.
  Stream<(String, File)> _desktopFiles(Directory root) =>
      listDesktopFiles(root);
}

/// `.desktop` files below [root] with their desktop file id: the relative path
/// with `/` turned into `-`, as the freedesktop spec specifies.
Stream<(String, File)> listDesktopFiles(Directory root) async* {
  final List<FileSystemEntity> entities;
  try {
    entities = await root.list(recursive: true, followLinks: false).toList();
  } on FileSystemException {
    return;
  }
  entities.sort((a, b) => a.path.compareTo(b.path));
  for (final entity in entities) {
    if (!entity.path.endsWith('.desktop')) continue;
    final File file;
    if (entity is File) {
      file = entity;
    } else if (entity is Link &&
        await FileSystemEntity.type(entity.path) == FileSystemEntityType.file) {
      file = File(entity.path);
    } else {
      continue;
    }
    final relative = p.posix.joinAll(
      p.split(p.relative(entity.path, from: root.path)),
    );
    yield (relative.replaceAll('/', '-'), file);
  }
}

class DesktopEntries extends DesktopFileSource {
  DesktopEntries(super.environment);

  @override
  CatalogSourceKind get kind => CatalogSourceKind.desktop;

  @override
  List<String> get directories => environment.desktopApplicationDirs;

  @override
  bool accepts(String fileId, DesktopEntry entry) {
    final program = p.posix.basename(entry.argv.first);
    if (program == 'flatpak') return false;
    if (program == 'steam' || program == 'steam-runtime') return false;
    return !entry.argv.any((argument) => argument.startsWith('steam://'));
  }

  @override
  ApplicationLaunchSpec launchSpecFor(String fileId, DesktopEntry entry) =>
      ApplicationLaunchSpec(
        executable: entry.argv.first,
        arguments: entry.argv.skip(1).toList(growable: false),
        cwd: entry.path,
      );
}
