// The games found in the folders picked in Settings, as catalogue tiles.

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/shared/assets/cache_root.dart';
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';

/// Scan of the configured game folders. It reruns when the list of folders
/// changes, or when Settings → Games asks for a new scan (invalidation).
final gameExecutablesProvider = FutureProvider<List<GameExecutable>>((
  ref,
) async {
  ref.watch(gameFoldersKeyProvider);
  final folders = ref.read(settingsProvider).gameFolders;
  if (folders.isEmpty) return const [];
  return ref.watch(gameLibraryPortProvider).scan(folders);
});

final gameArtworkCacheRootProvider = Provider<String>(
  (_) => '${launcherCacheRoot()}/games/artwork',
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
  await _prune(cache, artwork.values.toSet());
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
        namespace: 'games',
        sourceId: game.path,
        source: const CatalogSource(
          kind: CatalogSourceKind.local,
          groupId: 'games',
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
/// are this layer's business. Files are named after their content: a cover
/// replaced on disk gets a new name, so the image cache never shows the old
/// one, and two executables of one game share a file.
Future<String?> _cachedArtwork(
  GameLibraryPort library,
  String cache,
  GameExecutable game,
) async {
  try {
    final artwork = await library.artwork(game);
    if (artwork == null ||
        artwork.bytes.length > maxArtworkBytes ||
        !isDisplayableImage(artwork.bytes)) {
      return null;
    }
    final file = File(p.join(cache, '${sha1.convert(artwork.bytes)}.img'));
    if (!await file.exists()) {
      await file.parent.create(recursive: true);
      // Written aside then renamed: a file cut short by a crash would
      // otherwise be trusted on every later scan.
      final partial = File('${file.path}.part');
      await partial.writeAsBytes(artwork.bytes, flush: true);
      await partial.rename(file.path);
    }
    return file.path;
  } on GameLibraryException {
    return null;
  } on FileSystemException {
    // Missing artwork is local to one tile and must not fail the catalogue.
    return null;
  }
}

Future<void> _prune(String cache, Set<String> kept) async {
  try {
    await for (final entity in Directory(cache).list()) {
      if (entity is File && !kept.contains(entity.path)) await entity.delete();
    }
  } on FileSystemException {
    // No cache yet, or one we cannot clean: neither hides a cover.
  }
}
