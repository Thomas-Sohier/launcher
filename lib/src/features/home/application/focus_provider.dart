// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/catalog/catalog_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';

// --- Home-grid focus --------------------------------------------------------

final focusProvider = NotifierProvider<FocusNotifier, FocusState>(
  FocusNotifier.new,
);

class FocusNotifier extends Notifier<FocusState> {
  @override
  FocusState build() {
    // Écoute dynamique des sections sans réinitialiser la position du curseur
    ref.listen(sectionsProvider, (_, nextSections) {
      _updateSections(nextSections);
    });

    return FocusState(sections: ref.read(sectionsProvider));
  }

  void _updateSections(List<CatalogSection> newSections) {
    if (newSections.isEmpty) {
      state = state.copyWith(sections: const [], sectionIndex: 0, tileIndex: 0);
      return;
    }
    final oldId = state.selectedNode?.id;
    final oldIndex = state.tileIndex;
    // Follow the section by name, not by position: the favourites row comes
    // and goes at the top of the list (Y), which would otherwise shift every
    // section index under the cursor.
    final oldName = state.currentSection?.name;
    final sameName = oldName == null
        ? -1
        : newSections.indexWhere((section) => section.name == oldName);
    final newSectionIndex = sameName >= 0
        ? sameName
        : state.sectionIndex.clamp(0, newSections.length - 1);
    final actualPath = [...state.folderPath];
    var nodes = newSections[newSectionIndex].entries;
    while (true) {
      var valid = true;
      nodes = newSections[newSectionIndex].entries;
      for (final id in actualPath) {
        final folders = nodes.whereType<CatalogFolder>().where(
          (f) => f.id == id,
        );
        if (folders.isEmpty) {
          valid = false;
          break;
        }
        nodes = folders.first.children;
      }
      if (valid || actualPath.isEmpty) break;
      actualPath.removeLast();
    }
    final byId = nodes.indexWhere((node) => node.id == oldId);
    final newTileIndex = nodes.isEmpty
        ? 0
        : byId >= 0
        ? byId
        : oldIndex.clamp(0, nodes.length - 1);
    state = state.copyWith(
      sections: newSections,
      sectionIndex: newSectionIndex,
      tileIndex: newTileIndex,
      folderPath: actualPath,
    );
  }

  /// Renvoie true si le curseur a effectivement bougé, false si butée atteinte (utile pour les SFX).
  bool left() {
    if (state.region == FocusRegion.tiles) {
      if (state.tileIndex > 0) {
        state = state.copyWith(tileIndex: state.tileIndex - 1);
        return true;
      }
    } else if (state.dockIndex > 0) {
      state = state.copyWith(dockIndex: state.dockIndex - 1);
      return true;
    }
    return false;
  }

  bool right() {
    if (state.region == FocusRegion.tiles) {
      final n = state.currentEntries.length;
      if (state.tileIndex < n - 1) {
        state = state.copyWith(tileIndex: state.tileIndex + 1);
        return true;
      }
    } else if (state.dockIndex < state.dock.length - 1) {
      state = state.copyWith(dockIndex: state.dockIndex + 1);
      return true;
    }
    return false;
  }

  bool openSelectedFolder() {
    final folder = state.selectedNode;
    if (folder is! CatalogFolder) return false;
    final remembered = state.rememberedSelectionByPath;
    final path = [...state.folderPath, folder.id];
    final key = '/${path.join('/')}';
    final wanted = remembered[key];
    final index = folder.children.indexWhere((node) => node.id == wanted);
    state = state.copyWith(
      folderPath: path,
      tileIndex: index < 0 ? 0 : index,
      region: FocusRegion.tiles,
    );
    return true;
  }

  bool back() {
    if (state.folderPath.isEmpty) return false;
    final folderId = state.folderPath.last;
    final remembered = {...state.rememberedSelectionByPath};
    final selected = state.selectedNode;
    if (selected != null) remembered[state.catalogPath] = selected.id;
    final path = state.folderPath.sublist(0, state.folderPath.length - 1);
    var nodes = state.currentSection?.entries ?? const <CatalogNode>[];
    for (final id in path) {
      nodes = nodes
          .whereType<CatalogFolder>()
          .firstWhere((f) => f.id == id)
          .children;
    }
    final index = nodes.indexWhere((node) => node.id == folderId);
    state = state.copyWith(
      folderPath: path,
      tileIndex: index < 0 ? 0 : index,
      rememberedSelectionByPath: remembered,
      region: FocusRegion.tiles,
    );
    return true;
  }

  bool down() {
    if (state.region == FocusRegion.tiles) {
      // Inside a folder the tiles form a grid: down moves one row down, and
      // only leaves for the dock once the last row is reached.
      if (state.isFolderOpen) {
        final next = state.tileIndex + state.tilesPerRow;
        if (next < state.currentEntries.length) {
          state = state.copyWith(tileIndex: next);
          return true;
        }
      }
      state = state.copyWith(region: FocusRegion.dock);
      return true;
    }
    return false;
  }

  bool up() {
    if (state.region == FocusRegion.dock) {
      state = state.copyWith(region: FocusRegion.tiles);
      return true;
    }
    if (state.isFolderOpen) {
      final previous = state.tileIndex - state.tilesPerRow;
      if (previous >= 0) {
        state = state.copyWith(tileIndex: previous);
        return true;
      }
    }
    return false;
  }

  /// Columns of the open-folder grid, published by the layout that renders it.
  /// Idempotent: the layout may call it on every frame.
  void setTilesPerRow(int columns) {
    if (columns < 1 || columns == state.tilesPerRow) return;
    state = state.copyWith(tilesPerRow: columns);
  }

  bool nextSection() {
    if (state.sections.length < 2) return false;
    state = state.copyWith(
      sectionIndex: (state.sectionIndex + 1) % state.sections.length,
      tileIndex: 0,
      region: FocusRegion.tiles,
    );
    return true;
  }

  bool previousSection() {
    if (state.sections.length < 2) return false;
    final len = state.sections.length;
    state = state.copyWith(
      sectionIndex: (state.sectionIndex - 1 + len) % len,
      tileIndex: 0,
      region: FocusRegion.tiles,
    );
    return true;
  }
}

// --- Sélecteurs haute performance pour le Home Grid ---

/// Permet à la grille de jeux d'ignorer complètement les navigations dans le dock.
final isTilesFocusedProvider = Provider<bool>((ref) {
  return ref.watch(focusProvider.select((s) => s.region == FocusRegion.tiles));
});

/// Ne rebuilde que si la tuile active change.
final selectedTileIndexProvider = Provider<int>((ref) {
  return ref.watch(focusProvider.select((s) => s.tileIndex));
});
