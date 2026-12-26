// What Settings › Applications › Add an application offers before the file
// browser: the Flatpaks, the `.desktop` entries and the programs (`.exe`,
// AppImage) found on this machine, in one list, whether or not Settings ›
// Library shows them on the home screen by itself.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/shared/assets/artwork_cache.dart';
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/io/atomic_file.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Sources offered next to the programs. Steam and emulated games are not
/// there: their tiles come with what starting and closing them needs.
const _sources = [CatalogSourceKind.flatpak, CatalogSourceKind.desktop];

enum InstalledStatus {
  available,

  /// An entry of the configuration already starts it.
  added,

  /// Its source already gives it a tile.
  automatic,
}

@immutable
class InstalledApplication {
  const InstalledApplication({
    required this.kind,
    required this.application,
    this.artwork,
    this.status = InstalledStatus.available,
  });

  /// `flatpak`, `desktop`, or `pcGame` for a program, whose source id is its
  /// path.
  final CatalogSourceKind kind;
  final SourceApplication application;

  /// Cached picture, or null.
  final String? artwork;
  final InstalledStatus status;

  String get title => application.title;

  /// Id of the entry it becomes in `config.toml`.
  String get entryId => kind == CatalogSourceKind.pcGame
      ? manualEntryId(application.sourceId)
      : entryIdFor(title, '${kind.name}:${application.sourceId}');

  /// Id of the tile it has when its source is shown on the home screen.
  String get _tileId => switch (kind) {
    CatalogSourceKind.pcGame => '$pcGamesNamespace:${application.sourceId}',
    _ => '${kind.name}:${application.sourceId}',
  };

  /// Whether [entry] starts this application, even written by hand with a full
  /// path or, for a Flatpak, with other options.
  bool isStartedBy(MenuEntry entry) {
    if (entry.id == entryId) return true;
    if (kind == CatalogSourceKind.pcGame) {
      return _starts(entry.exec, entry.args, application.sourceId);
    }
    final spec = application.launchSpec;
    if (p.posix.basename(entry.exec) != p.posix.basename(spec.executable)) {
      return false;
    }
    return kind == CatalogSourceKind.flatpak
        ? entry.args.contains(application.sourceId)
        : listEquals(entry.args, spec.arguments);
  }

  InstalledApplication _withStatus(InstalledStatus status) =>
      InstalledApplication(
        kind: kind,
        application: application,
        artwork: artwork,
        status: status,
      );

  @override
  bool operator ==(Object other) =>
      other is InstalledApplication &&
      kind == other.kind &&
      application == other.application &&
      artwork == other.artwork &&
      status == other.status;

  @override
  int get hashCode => Object.hash(kind, application, artwork, status);
}

/// Whether the command [executable] [arguments] runs the program at [path].
bool _starts(String executable, List<String> arguments, String path) =>
    executable == path || arguments.contains(path);

/// Scanned each time the page opens: an application installed meanwhile shows.
final _foundProvider = FutureProvider.autoDispose<List<InstalledApplication>>((
  ref,
) async {
  final (sources, programs) = await (
    Future.wait([
      for (final kind in _sources)
        ref.watch(installedTilesProvider(kind).future),
    ]),
    ref.watch(_programsProvider.future),
  ).wait;
  final installed = [
    for (final (index, kind) in _sources.indexed)
      for (final (:application, :artwork) in sources[index])
        InstalledApplication(
          kind: kind,
          application: application,
          artwork: artwork,
        ),
  ];
  return [
    ...installed,
    // An AppImage with its `.desktop` entry is the same application.
    for (final program in programs)
      if (!installed.any(
        (other) => _starts(
          other.application.launchSpec.executable,
          other.application.launchSpec.arguments,
          program.application.sourceId,
        ),
      ))
        program,
  ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
});

final _programsProvider =
    FutureProvider.autoDispose<List<InstalledApplication>>((ref) async {
      final library = ref.watch(gameLibraryPortProvider);
      final cache = p.join(ref.read(appSourceCacheRootProvider), 'programs');
      final scanning = Stopwatch()..start();
      final programs = await library.suggestions();
      Log.catalog.info(
        'programs: ${programs.length} (${scanning.elapsedMilliseconds} ms)',
      );
      final cached = await cacheAndPruneArtwork(
        cache,
        programs,
        (program) async => (await library.artwork(program))?.bytes,
      );
      return [
        for (final (program, artwork) in cached)
          InstalledApplication(
            kind: CatalogSourceKind.pcGame,
            application: SourceApplication(
              sourceId: program.path,
              title: program.title,
              launchSpec: library.launchSpec(program),
            ),
            artwork: artwork,
          ),
      ];
    });

/// Everything found, sorted by title. The status follows the configuration
/// without scanning again.
final installedApplicationsProvider =
    Provider.autoDispose<AsyncValue<ValueList<InstalledApplication>>>((ref) {
      final entries = ref.watch(
        configProvider.select(
          (config) => config.value?.allEntries ?? const <MenuEntry>[],
        ),
      );
      final shown = {
        for (final application in ref.watch(catalogApplicationsProvider))
          application.id,
      };
      return ref
          .watch(_foundProvider)
          .whenData(
            (found) => ValueList([
              for (final application in found)
                application._withStatus(
                  entries.any(application.isStartedBy)
                      ? InstalledStatus.added
                      : shown.contains(application._tileId)
                      ? InstalledStatus.automatic
                      : InstalledStatus.available,
                ),
            ]),
          );
    });

/// The entry of [installed]. Its picture is copied next to the configuration,
/// under [configDir]: the cache it comes from is emptied at will.
Future<MenuEntry> installedEntry(
  InstalledApplication installed, {
  required String configDir,
}) async {
  final spec = installed.application.launchSpec;
  final id = installed.entryId;
  return MenuEntry(
    id: id,
    title: installed.title,
    icon: await _keepPicture(installed.artwork, id, configDir),
    exec: spec.executable,
    args: spec.arguments,
    cwd: spec.cwd,
  );
}

/// Path of the copy, relative to [configDir]; null without a picture, or when
/// it cannot be written: the tile then keeps its generated cover.
Future<String?> _keepPicture(
  String? artwork,
  String id,
  String configDir,
) async {
  if (artwork == null) return null;
  try {
    final bytes = await File(artwork).readAsBytes();
    if (!isValidArtworkBytes(bytes)) return null;
    final relative = 'icons/$id.${isPng(bytes) ? 'png' : 'img'}';
    await atomicWriteBytes(p.join(configDir, relative), bytes);
    return relative;
  } on FileSystemException catch (error) {
    Log.catalog.warning('picture of $id not kept', error);
    return null;
  }
}
