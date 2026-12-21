import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/diagnostics/build_counter.dart';

final catalogServiceCallCounterProvider = Provider<ServiceCallCounter>(
  (_) => ServiceCallCounter(),
);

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
  final hidden = ref.watch(hiddenEntryIdsProvider);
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
  // Executables found in the game folders picked in Settings.
  final games = ref
      .watch(gamesCatalogProvider)
      .where((application) => !hidden.contains(application.id))
      .toList(growable: false);
  // Installed applications: Steam, Flatpak and `.desktop` entries.
  final installed = ref
      .watch(appSourcesCatalogProvider)
      .where((application) => !hidden.contains(application.id))
      .toList(growable: false);
  // The seeded configuration contains an empty "Apps" section. Keep it when
  // there is no catalogue at all (so the empty-state UI remains meaningful),
  // but do not let it hide the games section once one exists.
  final visibleLocal = games.isEmpty && installed.isEmpty
      ? local
      : local
            .where((section) => section.entries.isNotEmpty)
            .toList(growable: false);
  final folderSources = ref.watch(folderSourcesProvider);
  final applications = <CatalogApplication>[
    for (final section in visibleLocal) ...section.entries,
    ...games,
    ...installed,
  ];
  // Last launched first, as on the console, unless Settings keep the order of
  // the configuration (`home_order`); a row longer than `home_row_limit` ends
  // on the "All software" grid (catalog_order.dart), in the order picked there
  // with L/R, which keeps following the history.
  final recent = ref.watch(launchOrderProvider);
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
  final favorites = byRecency(
    _favorites(ref.watch(favoriteEntriesProvider), applications),
    rowRecent,
  );
  final favoritesSection = favorites.isEmpty
      ? null
      : CatalogApplicationSection(
          name: strings.text('Favorites'),
          entries: favorites,
        );
  final installedBySource = [
    for (final kind in const [
      CatalogSourceKind.steam,
      CatalogSourceKind.flatpak,
      CatalogSourceKind.desktop,
    ])
      (kind, installed.where((a) => a.source.kind == kind).toList()),
  ].where((group) => group.$2.isNotEmpty);
  if (!CatalogOrganizer.groupsAny(folderSources)) {
    return List.unmodifiable([
      if (favoritesSection != null) favoritesSection,
      for (final section in visibleLocal) row(section.name, section.entries),
      if (games.isNotEmpty) row(strings.text('Games'), games),
      for (final (kind, applications) in installedBySource)
        row(strings.text(CatalogOrganizer.folderTitles[kind]!), applications),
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
/// pinned order (the order among those never launched). Ids that no longer exist (entry deleted from the config) are skipped instead of leaving a hole in the row.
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
