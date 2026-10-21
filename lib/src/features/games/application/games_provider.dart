// The games found in the folders picked in Settings, as catalogue tiles.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';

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

/// One local tile per executable. The id is the executable's path, so a game
/// hidden or pinned as a favourite stays so across scans.
final gamesCatalogProvider = Provider<List<CatalogApplication>>((ref) {
  final library = ref.watch(gameLibraryPortProvider);
  final games = ref.watch(gameExecutablesProvider).value ?? const [];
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
        launchSpec: library.launchSpec(game),
      ),
  ];
});
