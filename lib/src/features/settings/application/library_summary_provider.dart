// Counts of the sources and game folders, and the scan of all of them at once.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/settings/models/library_summary.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

final libraryScanProvider = NotifierProvider<LibraryScanNotifier, LibraryScan>(
  LibraryScanNotifier.new,
);

class LibraryScanNotifier extends Notifier<LibraryScan> {
  @override
  LibraryScan build() => const LibraryScanIdle();

  /// Goes through every enabled source and folder again and returns how many
  /// items they hold; null when a scan is already running. Throws what the
  /// folder scan throws: the sources report theirs as empty.
  Future<int?> run() async {
    if (state is LibraryScanRunning) return null;
    final before = state.last;
    state = LibraryScanRunning(before);
    var finished = before;
    try {
      for (final kind in installedSourceKinds) {
        ref.invalidate(appSourceTilesProvider(kind));
      }
      ref.invalidate(gameExecutablesProvider);
      final found = await Future.wait<List<Object?>>([
        for (final kind in installedSourceKinds)
          ref.read(appSourceTilesProvider(kind).future),
        ref.read(gameExecutablesProvider.future),
      ]);
      if (ref.mounted) finished = ref.read(clockProvider)();
      return found.fold<int>(0, (sum, items) => sum + items.length);
    } finally {
      if (ref.mounted) state = LibraryScanIdle(finished);
    }
  }
}

final librarySummaryProvider = Provider.autoDispose<LibrarySummary>((ref) {
  final settings = ref.watch(settingsProvider.select((s) => s.sources));
  final sources = <CatalogSourceKind, List<String>>{};
  for (final kind in installedSourceKinds) {
    final enabled = switch (kind) {
      CatalogSourceKind.steam => settings.steam,
      CatalogSourceKind.flatpak => settings.flatpak,
      CatalogSourceKind.desktop => settings.desktop,
      CatalogSourceKind.emulation => settings.emulation,
      _ => false,
    };
    if (!enabled) continue;
    if (ref.watch(appSourceTilesProvider(kind)) case AsyncValue(
      isLoading: false,
      :final value?,
    )) {
      sources[kind] = [for (final tile in value) tile.application.title];
    }
  }
  final games = switch (ref.watch(gameExecutablesProvider)) {
    AsyncValue(isLoading: false, hasError: false, :final value?) => value,
    _ => null,
  };
  return LibrarySummary(
    sources: sources,
    localGames: games?.length,
    folderGames: {
      if (games != null)
        for (final folder in ref.watch(gameFoldersProvider))
          folder: games.where((game) => p.isWithin(folder, game.path)).length,
    },
    scan: ref.watch(libraryScanProvider),
  );
});
