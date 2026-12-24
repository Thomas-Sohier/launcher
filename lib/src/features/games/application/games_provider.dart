// The games found in the folders picked in Settings, as catalogue tiles.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/shared/assets/artwork_cache.dart';
import 'package:switch_launcher/src/shared/assets/cache_root.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Scan of the configured game folders. It reruns when the list of folders
/// changes, or when Settings → Games asks for a new scan (invalidation).
final gameExecutablesProvider = FutureProvider<List<GameExecutable>>((
  ref,
) async {
  final folders = ref.watch(gameFoldersProvider);
  if (folders.isEmpty) return const [];
  final scanning = Stopwatch()..start();
  final games = await ref.watch(gameLibraryPortProvider).scan(folders);
  Log.catalog.info(
    'game folders: ${games.length} executables in ${folders.length} folders '
    '(${scanning.elapsedMilliseconds} ms)',
  );
  return games;
});

final gameArtworkCacheRootProvider = Provider<String>(
  (_) => p.join(launcherCacheRoot(), 'games', 'artwork'),
);

/// Cached artwork of the games found, by game path. It follows the scan, so
/// the tiles show up at once and their covers a moment later; files of games
/// no longer found are removed from the cache.
final gameArtworkProvider = FutureProvider<Map<String, String>>((ref) async {
  final games = await ref.watch(gameExecutablesProvider.future);
  final library = ref.watch(gameLibraryPortProvider);
  final cache = ref.read(gameArtworkCacheRootProvider);
  final found = await Future.wait(
    games.map(
      (game) async => (game.path, await _cachedArtwork(library, cache, game)),
    ),
  );
  final artwork = {
    for (final (path, file) in found)
      if (file != null) path: file,
  };
  await pruneArtworkCache(cache, artwork.values.toSet());
  return artwork;
});

/// One local tile per executable. The id is the executable's path, so a game
/// hidden or pinned as a favourite stays so across scans.
final gamesCatalogProvider = Provider<List<CatalogApplication>>((ref) {
  final library = ref.watch(gameLibraryPortProvider);
  final games = ref.watch(gameExecutablesProvider).value ?? const [];
  final artwork = ref.watch(gameArtworkProvider).value ?? const {};
  return [
    for (final game in games)
      CatalogApplicationAdapter(
        namespace: gamesGroupId,
        sourceId: game.path,
        source: const CatalogSource(
          kind: CatalogSourceKind.local,
          groupId: gamesGroupId,
        ),
        title: game.title,
        subtitle: game.folder,
        artwork: switch (artwork[game.path]) {
          final path? => Uri.file(path),
          null => null,
        },
        launchSpec: library.launchSpec(game),
      ),
  ];
});

/// The library hands over bytes; validating, caching and locating the file
/// are this layer's business (see `artwork_cache.dart`).
Future<String?> _cachedArtwork(
  GameLibraryPort library,
  String cache,
  GameExecutable game,
) async {
  try {
    final artwork = await library.artwork(game);
    return artwork == null
        ? null
        : await cacheArtworkBytes(cache, artwork.bytes);
  } on GameLibraryException {
    return null;
  }
}
