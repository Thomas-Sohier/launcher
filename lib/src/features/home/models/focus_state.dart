// Layer 5 — navigation model (§5.2, controller-first).
//
// Immutable snapshot of home-grid focus: which region is focused (tile row vs
// dock), the current section, the selected tile and dock button. Widgets read
// this and render focus; FocusNotifier (application/focus_provider.dart) maps
// input intents to new snapshots. Kept free of Flutter/Riverpod so it stays a
// plain, trivially testable value type.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';

import 'dock_action.dart';
import 'focus_region.dart';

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
  })  : sections = List.unmodifiable(sections),
        dock = List.unmodifiable(dock),
        folderPath = List.unmodifiable(folderPath),
        rememberedSelectionByPath = Map.unmodifiable(rememberedSelectionByPath);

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
  });

  final List<CatalogSection> sections;
  final List<DockAction> dock;
  final FocusRegion region;
  final int sectionIndex;
  final int tileIndex;
  final int dockIndex;
  final List<String> folderPath;
  final Map<String, String> rememberedSelectionByPath;

  String get catalogPath =>
      folderPath.isEmpty ? '/' : '/${folderPath.join('/')}';

  // --- Helpers de requêtage pour les sélecteurs UI (0 rebuild) -------------

  /// Vrai si le dock a le focus global ET que cet index précis est survolé.
  bool isDockFocused(int index) =>
      region == FocusRegion.dock && dockIndex == index;

  /// Vrai si la grille a le focus global ET que cette tuile précise est survolée.
  bool isTileFocused(int index) =>
      region == FocusRegion.tiles && tileIndex == index;

  bool get isDockRegion => region == FocusRegion.dock;
  bool get isTilesRegion => region == FocusRegion.tiles;

  // --- Getters sécurisés ---------------------------------------------------

  CatalogSection? get currentSection => sections.isEmpty
      ? null
      : sections[sectionIndex.clamp(0, sections.length - 1)];

  List<CatalogNode> get currentEntries {
    var nodes = currentSection?.entries ?? const <CatalogNode>[];
    for (final id in folderPath) {
      final folders = nodes.whereType<CatalogFolder>().where((f) => f.id == id);
      if (folders.isEmpty) return const [];
      nodes = folders.first.children;
    }
    return nodes;
  }

  CatalogNode? get selectedNode => currentEntries.isEmpty
      ? null
      : currentEntries[tileIndex.clamp(0, currentEntries.length - 1)];

  CatalogApplication? get selectedEntry => selectedNode is CatalogApplication
      ? selectedNode as CatalogApplication
      : null;

  CatalogFolder? get currentFolder {
    if (folderPath.isEmpty) return null;
    var nodes = currentSection?.entries ?? const <CatalogNode>[];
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
  }) {
    return FocusState._from(
      sections: sections == null ? this.sections : List.unmodifiable(sections),
      dock: dock == null ? this.dock : List.unmodifiable(dock),
      region: region ?? this.region,
      sectionIndex: sectionIndex ?? this.sectionIndex,
      tileIndex: tileIndex ?? this.tileIndex,
      dockIndex: dockIndex ?? this.dockIndex,
      folderPath:
          folderPath == null ? this.folderPath : List.unmodifiable(folderPath),
      rememberedSelectionByPath: rememberedSelectionByPath == null
          ? this.rememberedSelectionByPath
          : Map.unmodifiable(rememberedSelectionByPath),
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
          identical(sections, other.sections) &&
          identical(dock, other.dock) &&
          _listEquals(folderPath, other.folderPath) &&
          _mapEquals(
              rememberedSelectionByPath, other.rememberedSelectionByPath);

  @override
  int get hashCode => Object.hash(
        region,
        sectionIndex,
        tileIndex,
        dockIndex,
        identityHashCode(sections),
        identityHashCode(dock),
        Object.hashAll(folderPath),
        _mapHash(rememberedSelectionByPath),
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

int _mapHash<K, V>(Map<K, V> map) => map.entries
    .fold(0, (hash, entry) => hash ^ Object.hash(entry.key, entry.value));

bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}
