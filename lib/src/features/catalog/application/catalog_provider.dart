import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/home_order.dart';
import 'package:switch_launcher/src/features/catalog/application/app_sources_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/emulated_system.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/games/application/games_provider.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/shared/diagnostics/build_counter.dart';

final catalogServiceCallCounterProvider = Provider<ServiceCallCounter>(
  (_) => ServiceCallCounter(),
);

/// The catalogue's applications by origin, hidden tiles removed, and all of
/// them in one list.
typedef _CatalogParts = ({
  List<CatalogApplicationSection> local,
  List<CatalogApplication> games,
  List<CatalogApplication> installed,
  List<CatalogApplication> applications,
});

final _catalogPartsProvider = Provider<_CatalogParts>((ref) {
  final configured = ref.watch(
    configProvider.select(
      (config) => config.value?.sections ?? const <MenuSection>[],
    ),
  );
  // Tiles removed from the list through the Options menu: the config keeps the
  // entry, the catalogue skips it.
  final hidden = ref.watch(hiddenEntryIdsProvider);
  final library = ref.watch(gameLibraryPortProvider);
  CatalogApplicationAdapter localApplication(MenuEntry entry) =>
      CatalogApplicationAdapter(
        namespace: 'local',
        sourceId: entry.id,
        source: const CatalogSource(kind: CatalogSourceKind.local),
        title: entry.title,
        subtitle: entry.subtitle,
        badge: entry.badge,
        artwork: entry.artwork,
        launchSpec: manualLaunchSpec(entry, library),
      );
  final configuredLocal = configured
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
  // Installed applications: Steam, Flatpak, `.desktop` entries and emulated
  // games. An emulator whose games are listed is not listed again; hand-added
  // entries are elsewhere (`local`) and always stay.
  final installed = withoutEmulatorLaunchers(
    ref
        .watch(appSourcesCatalogProvider)
        .where((application) => !hidden.contains(application.id))
        .toList(growable: false),
  );
  // The seeded configuration contains an empty "Apps" section. Keep it when
  // there is no catalogue at all (so the empty-state UI remains meaningful),
  // but do not let it hide the games section once one exists.
  final local = games.isEmpty && installed.isEmpty
      ? configuredLocal
      : configuredLocal
            .where((section) => section.entries.isNotEmpty)
            .toList(growable: false);
  final applications = <CatalogApplication>[
    for (final section in local) ...section.entries,
    ...games,
    ...installed,
  ];
  return (
    local: local,
    games: games,
    installed: installed,
    applications: applications,
  );
});

/// Every application on offer, unordered: does not follow the history.
final catalogApplicationsProvider = Provider<List<CatalogApplication>>(
  (ref) =>
      ref.watch(_catalogPartsProvider.select((parts) => parts.applications)),
);

/// The "All software" grid, built once: the end of a cut row, and the
/// dock's Library button when no row is cut.
final allSoftwareProvider = Provider<AllSoftwareFolder>((ref) {
  final recent = ref.watch(launchOrderProvider);
  return AllSoftwareFolder(
    title: ref.watch(stringsProvider).text('All software'),
    children: byRecency(ref.watch(_catalogPartsProvider).applications, recent),
  );
});

/// History used to order the rows: it is only followed in `HomeOrder.recent`,
/// so a launch does not recompute the sections in configuration order.
final _rowRecentProvider = Provider<List<String>>((ref) {
  final homeOrder = ref.watch(
    settingsProvider.select((settings) => settings.home.order),
  );
  return homeOrder == HomeOrder.recent
      ? ref.watch(launchOrderProvider)
      : const <String>[];
});

/// Favourites pinned with Y get their own row, first, and are never cut
/// short: the user chose each of them. The tiles stay where they are in
/// their own sections, as on the console.
final favoritesSectionProvider = Provider<CatalogApplicationSection?>((ref) {
  final applications = ref.watch(
    _catalogPartsProvider.select((parts) => parts.applications),
  );
  final favorites = byRecency(
    _favorites(ref.watch(favoriteEntriesProvider), applications),
    ref.watch(_rowRecentProvider),
  );
  if (favorites.isEmpty) return null;
  return CatalogApplicationSection(
    name: ref.watch(stringsProvider).text('Favorites'),
    entries: favorites,
  );
});

/// Agrégation du catalogue : la configuration ne connaît plus les sources
/// distantes. Ajouter une source se fait ici, sans modifier le shell ou Settings.
///
/// [all] is the "All" row that leads the L/R cycle and is shown first: every
/// application at once. Only offered when there are several rows to cycle
/// (with a single one it would repeat it) and never in the folder layout,
/// whose "Accueil" row already holds everything.
final _baseSectionsProvider =
    Provider<({CatalogSection? all, List<CatalogSection> rows})>((ref) {
      final (:local, :games, :installed, :applications) = ref.watch(
        _catalogPartsProvider,
      );
      final folderSources = ref.watch(folderSourcesProvider);
      // Last launched first, as on the console, unless Settings keep the order of
      // the configuration (`home_order`); a row longer than `home_row_limit` ends
      // on the "All software" grid (catalog_order.dart), last launched first and
      // filtered there with L/R, which keeps following the history.
      final rowRecent = ref.watch(_rowRecentProvider);
      final limit = ref.watch(
        settingsProvider.select((settings) => settings.home.rowLimit),
      );
      final homeFilters = ref.watch(
        settingsProvider.select((settings) => settings.home.filters),
      );
      final strings = ref.watch(stringsProvider);
      // The "All software" grid follows the history: only a cut row needs it, so
      // a launch recomputes nothing while every row fits in config order.
      CatalogNodeSection row(String name, List<CatalogNode> entries) {
        final ordered = byRecency(entries, rowRecent);
        return CatalogNodeSection(
          name: name,
          entries: ordered.length <= limit
              ? ordered
              : withAllSoftware(ordered, ref.watch(allSoftwareProvider), limit),
        );
      }

      final installedByCategory = [
        for (final category in LibraryFilter.folders)
          (category, installed.where(category.matches).toList()),
      ].where((group) => group.$2.isNotEmpty);
      String titleOf(LibraryFilter category) => strings.text(category.label);
      if (CatalogOrganizer.grouped(folderSources).isEmpty) {
        if (!homeFilters) {
          return (
            all: null,
            rows: List<CatalogSection>.unmodifiable([
              if (applications.isEmpty)
                for (final section in local) row(section.name, section.entries)
              else
                row(strings.text('All'), applications),
            ]),
          );
        }
        final rows = List<CatalogSection>.unmodifiable([
          for (final section in local) row(section.name, section.entries),
          if (games.isNotEmpty) row(strings.text('Games'), games),
          for (final (category, applications) in installedByCategory)
            row(titleOf(category), applications),
        ]);
        return (
          all: rows.length < 2 ? null : row(strings.text('All'), applications),
          rows: rows,
        );
      }
      return (
        all: null,
        rows: List<CatalogSection>.unmodifiable([
          row(
            'Accueil',
            CatalogOrganizer(
              folderSources,
              titleOf,
            ).organize(byRecency(applications, rowRecent)),
          ),
        ]),
      );
    });

/// Rows: "All" first (the default view), then the favourites, then the
/// others. Those live in [_baseSectionsProvider], which does not follow the
/// favourites: pinning a tile (Y) only recomposes this list, it does not
/// rebuild Steam, Flatpak, Games or Applications.
final sectionsProvider = Provider<List<CatalogSection>>((ref) {
  final favorites = ref.watch(favoritesSectionProvider);
  final (:all, :rows) = ref.watch(_baseSectionsProvider);
  return List.unmodifiable([?all, if (favorites != null) favorites, ...rows]);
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
