// Layer 5 — navigation model (§5.2, controller-first).
//
// Immutable snapshot of home-grid focus: which region is focused (tile row vs
// dock), the current section, the selected tile and dock button. Widgets read
// this and render focus; the [FocusNotifier] (providers/ui_state.dart) maps
// input intents to new snapshots. Kept free of Flutter/Riverpod so it stays a
// plain, trivially testable value type.

import '../config/config_model.dart';

enum FocusRegion { tiles, dock }

/// Default dock composition (§5.1) — configurable later via theme hooks.
enum DockAction {
  allApps,
  categories,
  media,
  gallery,
  controllers,
  settings,
  power,
}

const List<DockAction> kDefaultDock = [
  DockAction.allApps,
  DockAction.categories,
  DockAction.media,
  DockAction.gallery,
  DockAction.controllers,
  DockAction.settings,
  DockAction.power,
];

/// Immutable focus/navigation snapshot for the home grid.
class FocusState {
  const FocusState({
    required this.sections,
    this.dock = kDefaultDock,
    this.region = FocusRegion.tiles,
    this.sectionIndex = 0,
    this.tileIndex = 0,
    this.dockIndex = 0,
  });

  final List<MenuSection> sections;
  final List<DockAction> dock;
  final FocusRegion region;
  final int sectionIndex;
  final int tileIndex;
  final int dockIndex;

  // --- Helpers de requêtage pour les sélecteurs UI (0 rebuild) -------------

  /// Vrai si le dock a le focus global ET que cet index précis est survolé.
  bool isDockFocused(int index) => region == FocusRegion.dock && dockIndex == index;

  /// Vrai si la grille a le focus global ET que cette tuile précise est survolée.
  bool isTileFocused(int index) => region == FocusRegion.tiles && tileIndex == index;

  bool get isDockRegion => region == FocusRegion.dock;
  bool get isTilesRegion => region == FocusRegion.tiles;

  // --- Getters sécurisés ---------------------------------------------------

  MenuSection? get currentSection => sections.isEmpty ? null : sections[sectionIndex.clamp(0, sections.length - 1)];

  MenuEntry? get selectedEntry {
    final s = currentSection;
    if (s == null || s.entries.isEmpty) return null;
    return s.entries[tileIndex.clamp(0, s.entries.length - 1)];
  }

  DockAction get selectedDock => dock[dockIndex.clamp(0, dock.length - 1)];

  // --- CopyWith -------------------------------------------------------------

  FocusState copyWith({
    List<MenuSection>? sections,
    List<DockAction>? dock,
    FocusRegion? region,
    int? sectionIndex,
    int? tileIndex,
    int? dockIndex,
  }) {
    return FocusState(
      sections: sections ?? this.sections,
      dock: dock ?? this.dock,
      region: region ?? this.region,
      sectionIndex: sectionIndex ?? this.sectionIndex,
      tileIndex: tileIndex ?? this.tileIndex,
      dockIndex: dockIndex ?? this.dockIndex,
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
          identical(dock, other.dock);

  @override
  int get hashCode => Object.hash(
        region,
        sectionIndex,
        tileIndex,
        dockIndex,
        identityHashCode(sections),
        identityHashCode(dock),
      );
}
