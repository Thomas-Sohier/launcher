// Installed applications (Steam, Flatpak, `.desktop`, emulation) as catalogue tiles.
//
// Each source is scanned on its own and only when enabled in Settings › Games
// (`source_*`); a failing source gives an empty list and never hides the
// others. Covers are cached by content, like the local games'.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/assets/artwork_cache.dart';
import 'package:switch_launcher/src/shared/assets/cache_root.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

final appSourceCacheRootProvider = Provider<String>(
  (_) => p.join(launcherCacheRoot(), 'apps', 'artwork'),
);

/// Source kinds of the installed-application ports, in catalogue order.
const installedSourceKinds = [
  CatalogSourceKind.steam,
  CatalogSourceKind.flatpak,
  CatalogSourceKind.desktop,
  CatalogSourceKind.emulation,
];

/// Whether Settings turns [kind] on.
bool appSourceEnabled(Settings settings, CatalogSourceKind kind) =>
    switch (kind) {
      CatalogSourceKind.steam => settings.sources.steam,
      CatalogSourceKind.flatpak => settings.sources.flatpak,
      CatalogSourceKind.desktop => settings.sources.desktop,
      CatalogSourceKind.emulation => settings.sources.emulation,
      CatalogSourceKind.local || CatalogSourceKind.other => false,
    };

/// An installed application with the file of its cover, when it has one.
typedef SourceTile = ({SourceApplication application, String? artwork});

/// What one source found. Invalidate to rescan (Settings › Games › Refresh).
final appSourceTilesProvider =
    FutureProvider.family<List<SourceTile>, CatalogSourceKind>((
      ref,
      kind,
    ) async {
      final enabled = ref.watch(
        settingsProvider.select((settings) => appSourceEnabled(settings, kind)),
      );
      if (!enabled) return const [];
      final ports = ref.watch(appSourcePortsProvider);
      final port = ports.where((port) => port.kind == kind).firstOrNull;
      if (port == null) return const [];
      final cache = p.join(ref.read(appSourceCacheRootProvider), kind.name);
      final List<SourceApplication> applications;
      final scanning = Stopwatch()..start();
      try {
        applications = await port.scan();
      } on AppSourceException catch (e) {
        Log.catalog.warning('source ${kind.name}: scan failed', e);
        return const [];
      } on Exception catch (e) {
        Log.catalog.warning('source ${kind.name}: scan failed', e);
        return const [];
      }
      Log.catalog.info(
        'source ${kind.name}: ${applications.length} applications '
        '(${scanning.elapsedMilliseconds} ms)',
      );
      final tiles = await Future.wait(
        applications.map((application) async {
          String? file;
          try {
            final artwork = await port.artwork(application);
            if (artwork != null) {
              file = await cacheArtworkBytes(cache, artwork.bytes);
            }
          } on Exception {
            file = null; // a missing cover is local to one tile
          }
          return (application: application, artwork: file);
        }),
      );
      await pruneArtworkCache(cache, {
        for (final tile in tiles)
          if (tile.artwork != null) tile.artwork!,
      });
      return tiles;
    });

/// The tiles of every enabled source, in catalogue order: Steam, Flatpak,
/// `.desktop`, then emulation. Ids are `steam:<appid>`, `flatpak:<appid>`,
/// `desktop:<file>` and `emulation:<system>:<rom>`.
final appSourcesCatalogProvider = Provider<List<CatalogApplication>>((ref) {
  return [
    for (final kind in installedSourceKinds)
      for (final tile
          in ref.watch(appSourceTilesProvider(kind)).value ??
              const <SourceTile>[])
        CatalogApplicationAdapter(
          namespace: kind.name,
          sourceId: tile.application.sourceId,
          source: CatalogSource(kind: kind),
          title: tile.application.title,
          artwork: switch (tile.artwork) {
            final path? => Uri.file(path),
            null => null,
          },
          launchSpec: tile.application.launchSpec,
        ),
  ];
});
