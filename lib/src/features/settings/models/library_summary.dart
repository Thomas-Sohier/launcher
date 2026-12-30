// What Settings › Library reads: how much each source and each game folder
// holds, and when they were last gone through.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';

/// The scan asked for from Settings.
@immutable
sealed class LibraryScan {
  const LibraryScan(this.last);

  /// End of the last one asked for; null: only the one of the start-up.
  final DateTime? last;
}

final class LibraryScanIdle extends LibraryScan {
  const LibraryScanIdle([super.last]);

  @override
  bool operator ==(Object other) =>
      other is LibraryScanIdle && last == other.last;

  @override
  int get hashCode => Object.hash(LibraryScanIdle, last);
}

final class LibraryScanRunning extends LibraryScan {
  const LibraryScanRunning([super.last]);

  @override
  bool operator ==(Object other) =>
      other is LibraryScanRunning && last == other.last;

  @override
  int get hashCode => Object.hash(LibraryScanRunning, last);
}

@immutable
class LibrarySummary {
  const LibrarySummary({
    this.sources = const {},
    this.folderGames = const {},
    this.localGames,
    this.scan = const LibraryScanIdle(),
  });

  /// Titles found by each source that is on; a source still scanning is
  /// missing.
  final Map<CatalogSourceKind, List<String>> sources;

  /// Games found below each folder; empty until the scan is over.
  final Map<String, int> folderGames;

  /// Games of all folders together (a folder can hold another); null while
  /// scanning or when the scan failed.
  final int? localGames;
  final LibraryScan scan;

  int get total =>
      sources.values.fold(0, (sum, titles) => sum + titles.length) +
      (localGames ?? 0);

  @override
  bool operator ==(Object other) =>
      other is LibrarySummary &&
      sources.length == other.sources.length &&
      sources.entries.every((e) => listEquals(e.value, other.sources[e.key])) &&
      mapEquals(folderGames, other.folderGames) &&
      localGames == other.localGames &&
      scan == other.scan;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(
      sources.entries.map((e) => Object.hash(e.key, Object.hashAll(e.value))),
    ),
    Object.hashAllUnordered(
      folderGames.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    localGames,
    scan,
  );
}

/// What a folder lies on, as far as its path tells.
enum FolderStorage {
  internal('Internal storage'),
  card('microSD card'),
  external('External storage');

  const FolderStorage(this.label);

  /// AppStrings key.
  final String label;

  static FolderStorage of(String folder) {
    if (folder.contains('/mmcblk')) return card;
    return folder.startsWith('/run/media/') ||
            folder.startsWith('/media/') ||
            folder.startsWith('/mnt/')
        ? external
        : internal;
  }
}
