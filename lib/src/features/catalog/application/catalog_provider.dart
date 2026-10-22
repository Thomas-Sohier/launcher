import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/features/settings/application/moonlight_settings_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/moonlight_providers.dart';
import 'package:switch_launcher/src/shared/assets/cache_root.dart';
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';
import 'package:switch_launcher/src/shared/diagnostics/build_counter.dart';

final catalogServiceCallCounterProvider = Provider<ServiceCallCounter>(
  (_) => ServiceCallCounter(),
);

final moonlightArtworkCacheRootProvider = Provider<String>(
  (_) => '${launcherCacheRoot()}/moonlight/artwork',
);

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
  // Last launched first, as on the console, unless Settings keep the order of
  // the configuration (`home_order`); a row longer than `home_row_limit` ends
  // on the "All software" grid (catalog_order.dart), in the order picked there
  // with L/R, which keeps following the history.
  final recent = ref.watch(launchHistoryProvider).value ?? const <String>[];
  final homeOrder = ref.watch(
    settingsProvider.select((settings) => settings.homeOrder),
  );
  final rowRecent = homeOrder == HomeOrder.recent ? recent : const <String>[];
  final limit = ref.watch(
    settingsProvider.select((settings) => settings.homeRowLimit),
  );
  final strings = ref.watch(stringsProvider);
  final sort = ref.watch(
    settingsProvider.select((settings) => settings.allSoftwareSort),
  );
  final all = AllSoftwareFolder(
    title: strings.text('All software'),
    children: bySoftwareSort(applications, recent, sort),
    sort: sort,
  );
  CatalogNodeSection row(String name, List<CatalogNode> entries) =>
      CatalogNodeSection(
        name: name,
        entries: withAllSoftware(byRecency(entries, rowRecent), all, limit),
      );
  // Favourites pinned with Y get their own row, first, and are never cut
  // short: the user chose each of them. The tiles stay where they are in
  // their own sections, as on the console.
  ref.watch(favoriteEntriesKeyProvider);
  final favorites = byRecency(
    _favorites(ref.read(settingsProvider).favoriteEntries, applications),
    rowRecent,
  );
  final favoritesSection = favorites.isEmpty
      ? null
      : CatalogApplicationSection(
          name: strings.text('Favorites'),
          entries: favorites,
        );
  if (!folderSources.contains('local') &&
      !folderSources.contains('moonlight')) {
    return List.unmodifiable([
      if (favoritesSection != null) favoritesSection,
      for (final section in visibleLocal) row(section.name, section.entries),
      if (games.isNotEmpty) row(strings.text('Games'), games),
      if (remote.isNotEmpty) row('Moonlight', remote),
    ]);
  }
  return [
    if (favoritesSection != null) favoritesSection,
    row(
      'Accueil',
      CatalogOrganizer(
        folderSources,
      ).organize(byRecency(applications, rowRecent)),
    ),
  ];
});

/// Pinned ids resolved against the applications currently on offer, in the
/// pinned order (the order among those never launched). Ids that no longer exist (entry deleted from the config, a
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
    if (artwork == null ||
        artwork.bytes.length > maxArtworkBytes ||
        !isDisplayableImage(artwork.bytes)) {
      return null;
    }
    await file.parent.create(recursive: true);
    await file.writeAsBytes(artwork.bytes, flush: true);
    return path;
  } on MoonlightException {
    // Missing artwork is local to one tile and must not fail the catalogue.
    return null;
  }
}

Future<bool> _isValidImage(File file) async {
  if (!await file.exists() || await file.length() > maxArtworkBytes) {
    return false;
  }
  final head = await file
      .openRead(0, 12)
      .fold<List<int>>(<int>[], (buffer, chunk) => buffer..addAll(chunk));
  return isDisplayableImage(head);
}
