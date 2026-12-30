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
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

/// The catalogue's applications by origin, hidden tiles removed, and all of
/// them in one list.
typedef _CatalogParts = ({
  List<CatalogApplicationSection> local,
  List<CatalogApplication> games,
  List<CatalogApplication> installed,
  List<CatalogApplication> applications,
  List<CatalogApplication> allDetected,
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
  final customArtworks = ref.watch(
    settingsProvider.select((s) => ValueMap(s.sources.customArtworks)),
  );
  CatalogApplication withCustomCover(CatalogApplication app) {
    final override = customArtworks[app.id];
    if (override == null || override.isEmpty) return app;
    return app.withArtwork(Uri.file(override));
  }

  final library = ref.watch(gameLibraryPortProvider);
  final configuredLocal = configured
      .map(
        (section) => CatalogApplicationSection(
          name: section.name,
          entries: section.entries
              .map((entry) {
                final autoIcon = entry.icon == null
                    ? ref.watch(automaticAppIconProvider(entry.exec)).value
                    : null;
                final effective = autoIcon == null
                    ? entry
                    : entry.copyWith(icon: autoIcon);
                return withCustomCover(
                  effective.toCatalogApplication(
                    launchSpec: manualLaunchSpec(entry, library),
                  ),
                );
              })
              .where((application) => !hidden.contains(application.id))
              .toList(growable: false),
        ),
      )
      .toList(growable: false);
  // Executables found in the game folders picked in Settings.
  final allGames = ref
      .watch(gamesCatalogProvider)
      .map(withCustomCover)
      .toList(growable: false);
  final games = allGames
      .where((application) => !hidden.contains(application.id))
      .toList(growable: false);
  // Installed applications: Steam, Flatpak, `.desktop` entries and emulated
  // games. An emulator whose games are listed is not listed again; hand-added
  // entries are elsewhere (`local`) and always stay.
  final rawInstalled = ref
      .watch(appSourcesCatalogProvider)
      .map(withCustomCover)
      .toList(growable: false);
  final installed = withoutEmulatorLaunchers(
    rawInstalled
        .where((application) => !hidden.contains(application.id))
        .toList(growable: false),
  );
  final allInstalled = withoutEmulatorLaunchers(rawInstalled);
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
  final allDetected = [...allGames, ...allInstalled]
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return (
    local: local,
    games: games,
    installed: installed,
    applications: applications,
    allDetected: List.unmodifiable(allDetected),
  );
});

/// Every application on offer, unordered: does not follow the history.
final catalogApplicationsProvider = Provider<List<CatalogApplication>>(
  (ref) =>
      ref.watch(_catalogPartsProvider.select((parts) => parts.applications)),
);

/// Every auto-detected application (Steam, Flatpak, emulation, local game
/// folders), including hidden ones so Settings › Applications can manage their
/// covers, provider mapping, favourites and visibility.
final detectedApplicationsProvider = Provider<List<CatalogApplication>>(
  (ref) =>
      ref.watch(_catalogPartsProvider.select((parts) => parts.allDetected)),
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
      final (:local, :games, :installed, :applications, allDetected: _) = ref
          .watch(_catalogPartsProvider);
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
