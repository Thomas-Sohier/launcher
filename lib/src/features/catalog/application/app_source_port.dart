// Contract of the installed-application sources: Steam games, Flatpaks and
// freedesktop `.desktop` entries.
//
// The catalogue talks to [AppSourcePort] only. A source lists what is
// installed *offline* (no daemon, no network) and says how each item starts;
// where its files live, which format they have and how a cover is found stay
// its business. Each platform gets its own files, selected in
// `providers/app_source_providers.dart` (AGENTS.md §Portabilité).
//
// Why a new port rather than extending `GameLibraryPort`: that one is about
// folders the player browses and executables found in them (roots, subfolders,
// scan of a path list). Installed-application sources have no folders to pick
// and no browser, so sharing the interface would force empty methods on every
// implementation.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

/// An installed application as a source publishes it, before it becomes a
/// catalogue tile (the catalogue namespaces [sourceId] and caches the cover).
@immutable
class SourceApplication {
  const SourceApplication({
    required this.sourceId,
    required this.title,
    required this.launchSpec,
  });

  /// Stable within the source: the Steam appid, the Flatpak application id or
  /// the `.desktop` file name. The catalogue id is `<kind>:<sourceId>`.
  final String sourceId;
  final String title;
  final ApplicationLaunchSpec launchSpec;

  @override
  bool operator ==(Object other) =>
      other is SourceApplication &&
      sourceId == other.sourceId &&
      title == other.title &&
      launchSpec == other.launchSpec;

  @override
  int get hashCode => Object.hash(sourceId, title, launchSpec);
}

/// A source that cannot be read, or one this platform lacks.
class AppSourceException implements Exception {
  const AppSourceException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class AppSourcePort {
  /// The kind its tiles carry; also the namespace of their ids.
  CatalogSourceKind get kind;

  /// Everything installed, sorted by title. A missing store (no Steam, no
  /// Flatpak) is an empty list, not an error.
  Future<List<SourceApplication>> scan();

  /// A picture of [application], or null when there is none: the tile keeps
  /// its placeholder. Never an error.
  Future<GameArtwork?> artwork(SourceApplication application);
}

/// Fallback for platforms without installed-application sources: the
/// catalogue stays usable and the source lists nothing.
class UnsupportedAppSource implements AppSourcePort {
  const UnsupportedAppSource(this.kind);

  @override
  final CatalogSourceKind kind;

  @override
  Future<List<SourceApplication>> scan() async => const [];

  @override
  Future<GameArtwork?> artwork(SourceApplication application) async => null;
}
