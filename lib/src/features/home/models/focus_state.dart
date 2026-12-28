// Layer 5 — navigation model (§5.2, controller-first).
//
// Immutable snapshot of home-grid focus: which region is focused (tile row vs
// dock), the current section, the selected tile and dock button. A session
// kept at the launcher (Guide › Home) leads the root row of every section. Widgets read
// this and render focus; FocusNotifier (application/focus_provider.dart) maps
// input intents to new snapshots. Kept free of Flutter/Riverpod so it stays a
// plain, trivially testable value type.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/home/models/dock_action.dart';
import 'package:switch_launcher/src/features/home/models/focus_region.dart';

export 'dock_action.dart';
export 'focus_region.dart';

/// Immutable focus/navigation snapshot for the home grid.
@immutable
class FocusState {
  FocusState({
    required List<CatalogSection> sections,
    List<DockAction> dock = kDefaultDock,
    this.region = FocusRegion.tiles,
    this.sectionIndex = 0,
    this.tileIndex = 0,
    this.dockIndex = 0,
    List<String> folderPath = const [],
    Map<String, String> rememberedSelectionByPath = const {},
    this.tilesPerRow = 1,
    this.session,
    this.libraryFilter = LibraryFilter.all,
    this.librarySort = LibrarySort.defaultOrder,
    this.libraryQuery = '',
    Map<String, Duration> playTimes = const {},
    this.library,
  }) : sections = List.unmodifiable(sections),
       dock = List.unmodifiable(dock),
       folderPath = List.unmodifiable(folderPath),
       rememberedSelectionByPath = Map.unmodifiable(rememberedSelectionByPath),
       playTimes = Map.unmodifiable(playTimes),
       currentEntries = _entriesOf(
         sections,
         sectionIndex,
         folderPath,
         session,
         libraryFilter,
         librarySort,
         libraryQuery,
         playTimes,
         library,
       );

  // Keeps unchanged collections identical, which is important for Riverpod
  // selectors (moving a tile must not rebuild the dock or status bar).
  const FocusState._from({
    required this.sections,
    required this.dock,
    required this.region,
    required this.sectionIndex,
    required this.tileIndex,
    required this.dockIndex,
    required this.folderPath,
    required this.rememberedSelectionByPath,
    required this.tilesPerRow,
    required this.session,
    required this.libraryFilter,
    required this.librarySort,
    required this.libraryQuery,
    required this.playTimes,
    required this.library,
    required this.currentEntries,
  });

  final List<CatalogSection> sections;
  final List<DockAction> dock;
  final FocusRegion region;
  final int sectionIndex;
  final int tileIndex;
  final int dockIndex;
  final List<String> folderPath;
  final Map<String, String> rememberedSelectionByPath;

  /// Columns of the open-folder grid, published by the layout (1 outside a
  /// folder). `up`/`down` move by whole rows with it, so the notifier never
  /// needs to know the screen.
  final int tilesPerRow;

  /// Application kept alive at the launcher (Guide › Home), or null. Its tile
  /// leads the root row of every section, moved there rather than duplicated.
  final CatalogApplication? session;

  /// Filter of the "All software" grid while it is open; ephemeral, back to
  /// [LibraryFilter.all] each time a folder opens or closes.
  final LibraryFilter libraryFilter;

  /// Sort order of the "All software" grid while it is open; ephemeral, back
  /// to [LibrarySort.defaultOrder] each time a folder opens or closes.
  final LibrarySort librarySort;

  /// Case-insensitive title query of the "All software" grid while it is
  /// open; ephemeral, cleared each time a folder opens or closes.
  final String libraryQuery;

  /// Total play time per application id, used when [librarySort] is
  /// [LibrarySort.playTime].
  final Map<String, Duration> playTimes;

  /// Tiles of the current view: the section row, or the open folder's
  /// children. Computed once per state and carried over while the view is the
  /// same, so selectors on it only fire when the tiles really change.
  final List<CatalogNode> currentEntries;

  /// The "All software" grid, reachable from the dock even when no row is cut
  /// short and ends on its tile.
  final AllSoftwareFolder? library;

  /// [row] plus [library], where folders of the first level are looked up.
  static List<CatalogNode> foldersOf(
    List<CatalogNode> row,
    AllSoftwareFolder? library,
  ) => library == null || row.contains(library) ? row : [...row, library];

  static List<CatalogNode> _entriesOf(
    List<CatalogSection> sections,
    int sectionIndex,
    List<String> folderPath,
    CatalogApplication? session,
    LibraryFilter filter,
    LibrarySort sort,
    String query,
    Map<String, Duration> playTimes,
    AllSoftwareFolder? library,
  ) {
    if (sections.isEmpty) return const [];
    final root = sections[sectionIndex.clamp(0, sections.length - 1)].entries;
    var nodes = root;
    for (final (depth, id) in folderPath.indexed) {
      if (depth == 0) nodes = foldersOf(root, library);
      final folders = nodes.whereType<CatalogFolder>().where((f) => f.id == id);
      if (folders.isEmpty) return const [];
      final folder = folders.first;
      if (folder is AllSoftwareFolder) {
        final filtered = filter.apply(
          folder.children.cast<CatalogApplication>(),
        );
        final needle = query.trim().toLowerCase();
        final matched = needle.isEmpty
            ? filtered
            : filtered
                  .where((app) => app.title.toLowerCase().contains(needle))
                  .toList(growable: false);
        nodes = sort.apply(matched, playTimes: playTimes);
      } else {
        nodes = folder.children;
      }
    }
    if (session == null || folderPath.isNotEmpty) return nodes;
    return List.unmodifiable([
      session,
      ...nodes.where((node) => node.id != session.id),
    ]);
  }

  bool get isFolderOpen => folderPath.isNotEmpty;

  String get catalogPath =>
      folderPath.isEmpty ? '/' : '/${folderPath.join('/')}';

  // --- Helpers de requêtage pour les sélecteurs UI (0 rebuild) -------------

  bool get isDockRegion => region == FocusRegion.dock;
  bool get isTilesRegion => region == FocusRegion.tiles;

  // --- Getters sécurisés ---------------------------------------------------

  CatalogSection? get currentSection => sections.isEmpty
      ? null
      : sections[sectionIndex.clamp(0, sections.length - 1)];

  CatalogNode? get selectedNode => currentEntries.isEmpty
      ? null
      : currentEntries[tileIndex.clamp(0, currentEntries.length - 1)];

  CatalogApplication? get selectedEntry => selectedNode is CatalogApplication
      ? selectedNode as CatalogApplication
      : null;

  CatalogFolder? get currentFolder {
    if (folderPath.isEmpty) return null;
    var nodes = foldersOf(currentSection?.entries ?? const [], library);
    CatalogFolder? result;
    for (final id in folderPath) {
      final folders = nodes.whereType<CatalogFolder>().where((f) => f.id == id);
      if (folders.isEmpty) return null;
      result = folders.first;
      nodes = result.children;
    }
    return result;
  }

  DockAction get selectedDock => dock[dockIndex.clamp(0, dock.length - 1)];

  /// Section name followed by the title of every folder down to the open one:
  /// `['Accueil', 'PC local']` reads as `Accueil › PC local`. Empty outside a
  /// folder, where the section name alone is enough.
  List<String> get breadcrumb {
    if (!isFolderOpen) return const [];
    final names = [if (currentSection != null) currentSection!.name];
    var nodes = foldersOf(currentSection?.entries ?? const [], library);
    for (final id in folderPath) {
      final folders = nodes.whereType<CatalogFolder>().where(
        (folder) => folder.id == id,
      );
      if (folders.isEmpty) break;
      names.add(folders.first.title);
      nodes = folders.first.children;
    }
    return names;
  }

  // --- CopyWith -------------------------------------------------------------

  FocusState copyWith({
    List<CatalogSection>? sections,
    List<DockAction>? dock,
    FocusRegion? region,
    int? sectionIndex,
    int? tileIndex,
    int? dockIndex,
    List<String>? folderPath,
    Map<String, String>? rememberedSelectionByPath,
    int? tilesPerRow,
    CatalogApplication? session,
    bool clearSession = false,
    LibraryFilter? libraryFilter,
    LibrarySort? librarySort,
    String? libraryQuery,
    Map<String, Duration>? playTimes,
    AllSoftwareFolder? library,
  }) {
    final nextSections = sections == null
        ? this.sections
        : List<CatalogSection>.unmodifiable(sections);
    final nextSectionIndex = sectionIndex ?? this.sectionIndex;
    final nextPath = folderPath == null
        ? this.folderPath
        : List<String>.unmodifiable(folderPath);
    final nextSession = clearSession ? null : session ?? this.session;
    final nextFilter = libraryFilter ?? this.libraryFilter;
    final nextSort = librarySort ?? this.librarySort;
    final nextQuery = libraryQuery ?? this.libraryQuery;
    final nextPlayTimes = playTimes == null
        ? this.playTimes
        : Map<String, Duration>.unmodifiable(playTimes);
    final nextLibrary = library ?? this.library;
    final samePlayTimes =
        nextSort != LibrarySort.playTime ||
        _mapEquals(nextPlayTimes, this.playTimes);
    final sameView =
        nextFilter == this.libraryFilter &&
        nextSort == this.librarySort &&
        nextQuery == this.libraryQuery &&
        samePlayTimes &&
        identical(nextLibrary, this.library) &&
        identical(nextSections, this.sections) &&
        nextSectionIndex == this.sectionIndex &&
        _listEquals(nextPath, this.folderPath) &&
        identical(nextSession, this.session);
    return FocusState._from(
      sections: nextSections,
      dock: dock == null ? this.dock : List.unmodifiable(dock),
      region: region ?? this.region,
      sectionIndex: nextSectionIndex,
      tileIndex: tileIndex ?? this.tileIndex,
      dockIndex: dockIndex ?? this.dockIndex,
      folderPath: nextPath,
      rememberedSelectionByPath: rememberedSelectionByPath == null
          ? this.rememberedSelectionByPath
          : Map.unmodifiable(rememberedSelectionByPath),
      tilesPerRow: tilesPerRow ?? this.tilesPerRow,
      session: nextSession,
      libraryFilter: nextFilter,
      librarySort: nextSort,
      libraryQuery: nextQuery,
      playTimes: nextPlayTimes,
      library: nextLibrary,
      currentEntries: sameView
          ? currentEntries
          : _entriesOf(
              nextSections,
              nextSectionIndex,
              nextPath,
              nextSession,
              nextFilter,
              nextSort,
              nextQuery,
              nextPlayTimes,
              nextLibrary,
            ),
    );
  }

  // --- Égalité par valeur (indispensable pour Riverpod & tests) --------------

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FocusState &&
          runtimeType == other.runtimeType &&
          region == other.region &&
          sectionIndex == other.sectionIndex &&
          tileIndex == other.tileIndex &&
          dockIndex == other.dockIndex &&
          tilesPerRow == other.tilesPerRow &&
          libraryFilter == other.libraryFilter &&
          librarySort == other.librarySort &&
          libraryQuery == other.libraryQuery &&
          identical(sections, other.sections) &&
          identical(dock, other.dock) &&
          identical(session, other.session) &&
          identical(library, other.library) &&
          _listEquals(folderPath, other.folderPath) &&
          _mapEquals(
            rememberedSelectionByPath,
            other.rememberedSelectionByPath,
          ) &&
          _mapEquals(playTimes, other.playTimes);

  @override
  int get hashCode => Object.hash(
    region,
    sectionIndex,
    tileIndex,
    dockIndex,
    tilesPerRow,
    libraryFilter,
    librarySort,
    libraryQuery,
    identityHashCode(sections),
    identityHashCode(dock),
    identityHashCode(session),
    Object.hashAll(folderPath),
    _mapHash(rememberedSelectionByPath),
    _mapHash(playTimes),
  );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

int _mapHash<K, V>(Map<K, V> map) => map.entries.fold(
  0,
  (hash, entry) => hash ^ Object.hash(entry.key, entry.value),
);

bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}
