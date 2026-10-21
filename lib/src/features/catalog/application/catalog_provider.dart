import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/settings/application/moonlight_settings_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/moonlight_providers.dart';
import 'package:switch_launcher/src/shared/diagnostics/build_counter.dart';

final catalogServiceCallCounterProvider = Provider<ServiceCallCounter>(
  (_) => ServiceCallCounter(),
);

final moonlightArtworkCacheRootProvider = Provider<String>((_) {
  final environment = Platform.environment;
  final home = environment['HOME'] ?? Directory.current.path;
  final cacheHome = environment['XDG_CACHE_HOME'];
  return cacheHome != null && cacheHome.isNotEmpty
      ? '$cacheHome/switch-launcher/moonlight/artwork'
      : '$home/.cache/switch-launcher/moonlight/artwork';
});

final moonlightApplicationsProvider =
    FutureProvider<List<MoonlightApplication>>((ref) async {
      final host = ref.watch(
        moonlightSettingsProvider.select((value) => value.value?.selectedHost),
      );
      if (host == null) return const [];
      ref.read(catalogServiceCallCounterProvider).markCall();
      // Artwork is fetched lazily, per tile, by the catalogue: a tile that is
      // never displayed costs no download, and the cache keeps a failed host
      // from being asked twice per refresh.
      return ref.read(moonlightPortProvider).applications(host.address);
    });

/// Agrégation du catalogue : la configuration ne connaît plus les sources
/// distantes. Ajouter une source se fait ici, sans modifier le shell ou Settings.
final sectionsProvider = Provider<List<CatalogSection>>((ref) {
  final configured = ref.watch(
    configProvider.select(
      (config) => config.value?.sections ?? const <MenuSection>[],
    ),
  );
  // Tiles removed from the list through the Options menu: the config keeps the
  // entry, the catalogue skips it.
  ref.watch(hiddenEntryIdsKeyProvider);
  final hidden = ref.read(settingsProvider).hiddenEntryIds;
  CatalogApplicationAdapter localApplication(MenuEntry entry) =>
      CatalogApplicationAdapter(
        namespace: 'local',
        sourceId: entry.id,
        source: const CatalogSource(kind: CatalogSourceKind.local),
        title: entry.title,
        subtitle: entry.subtitle,
        badge: entry.badge,
        artwork: entry.artwork,
        launchSpec: entry.launchSpec,
      );
  final local = configured
      .map(
        (section) => CatalogApplicationSection(
          name: section.name,
          entries: section.entries
              .map(localApplication)
              .where((application) => !hidden.contains(application.id))
              .toList(growable: false),
        ),
      )
      .toList(growable: false);
  final remote =
      (ref.watch(moonlightCatalogProvider).value ??
              const <CatalogApplication>[])
          .where((application) => !hidden.contains(application.id))
          .toList(growable: false);
  // Executables found in the game folders picked in Settings.
  final games = ref
      .watch(gamesCatalogProvider)
      .where((application) => !hidden.contains(application.id))
      .toList(growable: false);
  // The seeded configuration contains an empty "Apps" section. Keep it when
  // there is no catalogue at all (so the empty-state UI remains meaningful),
  // but do not let it hide the first games or remote section once one exists.
  final visibleLocal = remote.isEmpty && games.isEmpty
      ? local
      : local
            .where((section) => section.entries.isNotEmpty)
            .toList(growable: false);
  ref.watch(folderSourcesKeyProvider);
  final folderSources = ref.read(settingsProvider).folderSources;
  final applications = <CatalogApplication>[
    for (final section in visibleLocal) ...section.entries,
    ...games,
    ...remote,
  ];
  // Favourites pinned with Y get their own row, first, in the order the user
  // added them (the config list keeps that order). The tiles stay where they
  // are in their own sections, as on the console.
  ref.watch(favoriteEntriesKeyProvider);
  final favorites = _favorites(
    ref.read(settingsProvider).favoriteEntries,
    applications,
  );
  final favoritesSection = favorites.isEmpty
      ? null
      : CatalogApplicationSection(
          name: ref.watch(stringsProvider).text('Favorites'),
          entries: favorites,
        );
  if (!folderSources.contains('local') &&
      !folderSources.contains('moonlight')) {
    return List.unmodifiable([
      if (favoritesSection != null) favoritesSection,
      ...visibleLocal,
      if (games.isNotEmpty)
        CatalogApplicationSection(
          name: ref.watch(stringsProvider).text('Games'),
          entries: games,
        ),
      if (remote.isNotEmpty)
        CatalogApplicationSection(name: 'Moonlight', entries: remote),
    ]);
  }
  return [
    if (favoritesSection != null) favoritesSection,
    CatalogNodeSection(
      name: 'Accueil',
      entries: CatalogOrganizer(folderSources).organize(applications),
    ),
  ];
});

/// Pinned ids resolved against the applications currently on offer, in the
/// pinned order. Ids that no longer exist (entry deleted from the config, a
/// Moonlight host gone) are skipped instead of leaving a hole in the row.
List<CatalogApplication> _favorites(
  List<String> ids,
  List<CatalogApplication> applications,
) {
  final byId = {
    for (final application in applications) application.id: application,
  };
  return [
    for (final id in ids)
      if (byId[id] case final application?) application,
  ];
}

/// Alias explicite pour les consommateurs qui parlent en termes de catalogue.
final catalogSectionsProvider = sectionsProvider;

final moonlightCatalogProvider = FutureProvider<List<CatalogApplication>>((
  ref,
) async {
  final config = await ref.watch(moonlightSettingsProvider.future);
  final host = config.selectedHost;
  final apps = await ref.watch(moonlightApplicationsProvider.future);
  if (host == null) return const [];
  final moonlight = ref.read(moonlightPortProvider);
  final entries = await Future.wait(
    apps.map((app) async {
      final launch = moonlight.streamLaunch(
        host: host.address,
        application: app.title,
        profile: config.selectedProfile,
      );
      final artwork = await _cachedArtwork(ref, host.id, host.address, app.id);
      return CatalogApplicationAdapter(
        namespace: 'moonlight',
        sourceId: '${host.id}:${app.id}',
        source: CatalogSource(
          kind: CatalogSourceKind.moonlight,
          groupId: host.id,
        ),
        title: app.title,
        subtitle: host.name,
        badge: 'STREAM',
        artwork: artwork == null ? null : Uri.file(artwork),
        launchSpec: ApplicationLaunchSpec(
          executable: launch.executable,
          arguments: launch.arguments,
          profile: AppProfile.realtime,
          // Unlike the historical `close` value, this is an explicit request to
          // open the launcher menu. Moonlight must remain running and is never
          // suspended with SIGSTOP.
          guideAction: GuideAction.openMenu,
        ),
      );
    }),
  );
  return entries;
});

Future<String?> _cachedArtwork(
  Ref ref,
  String hostId,
  String address,
  int appId,
) async {
  final root = ref.read(moonlightArtworkCacheRootProvider);
  final path = '$root/$hostId/$appId.img';
  final file = File(path);
  if (await _isValidImage(file)) return path;
  if (await file.exists()) await file.delete();
  try {
    ref.read(catalogServiceCallCounterProvider).markCall();
    // The backend hands over bytes; caching, validating and locating the file
    // are this layer's business (XDG cache), never the contract's.
    final artwork = await ref
        .read(moonlightPortProvider)
        .artwork(address, appId);
    if (artwork == null || !_isValidImageBytes(artwork.bytes)) return null;
    await file.parent.create(recursive: true);
    await file.writeAsBytes(artwork.bytes, flush: true);
    return path;
  } on MoonlightException {
    // Missing artwork is local to one tile and must not fail the catalogue.
    return null;
  }
}

bool _isValidImageBytes(List<int> bytes) {
  if (bytes.length > 16 * 1024 * 1024) return false;
  const png = <int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  final isPng =
      bytes.length >= 8 &&
      List.generate(8, (index) => bytes[index] == png[index]).every((v) => v);
  final isJpeg =
      bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff;
  return isPng || isJpeg;
}

Future<bool> _isValidImage(File file) async {
  if (!await file.exists() || await file.length() > 16 * 1024 * 1024) {
    return false;
  }
  final head = await file
      .openRead(0, 8)
      .fold<List<int>>(<int>[], (buffer, chunk) => buffer..addAll(chunk));
  return _isValidImageBytes(head);
}
