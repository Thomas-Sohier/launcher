// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here: the retained
// session arrives already resolved through `retainedSessionProvider`.

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/providers/big_picture_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';
import 'package:switch_launcher/src/shared/navigation/kept_place.dart';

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
    ref.listen(retainedSessionProvider, (_, session) => _setSession(session));
    ref.listen(dockProvider, (_, dock) => _setDock(dock));
    ref.listen(
      playTimeProvider,
      (_, next) => state = state.copyWith(playTimes: next.value ?? const {}),
    );

    return FocusState(
      sections: ref.read(sectionsProvider),
      library: ref.read(allSoftwareProvider),
      session: ref.read(retainedSessionProvider),
      dock: ref.read(dockProvider),
      playTimes: ref.read(playTimeProvider).value ?? const {},
    );
  }

  /// A session kept at the launcher leads the root row and takes the cursor,
  /// like the suspended game on the console. When it goes (resumed, closed),
  /// the cursor stays on the same tile, found by id.
  void _setSession(CatalogApplication? session) {
    if (identical(session, state.session)) return;
    if (session != null) {
      state = state.copyWith(
        session: session,
        folderPath: const [],
        tileIndex: 0,
        region: FocusRegion.tiles,
      );
      return;
    }
    _reselect(state.copyWith(clearSession: true), state.selectedNode?.id);
  }

  /// The dock changed (Desktop button shown or hidden): the cursor stays on
  /// the same button when it is still there.
  void _setDock(List<DockAction> dock) {
    final current = state.selectedDock;
    final index = dock.indexOf(current);
    state = state.copyWith(
      dock: dock,
      dockIndex: index < 0 ? state.dockIndex.clamp(0, dock.length - 1) : index,
    );
  }

  /// Publishes [next] with the cursor on the node [id] when it is still in the
  /// view, else on the same index, clamped.
  void _reselect(FocusState next, String? id) {
    final nodes = next.currentEntries;
    final byId = nodes.indexWhere((node) => node.id == id);
    state = next.copyWith(
      tileIndex: byId >= 0
          ? byId
          : next.tileIndex.clamp(0, math.max(0, nodes.length - 1)),
    );
  }

  void _updateSections(List<CatalogSection> newSections) {
    if (newSections.isEmpty) {
      state = state.copyWith(sections: const [], sectionIndex: 0, tileIndex: 0);
      return;
    }
    final oldId = state.selectedNode?.id;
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
    final library = ref.read(allSoftwareProvider);
    while (true) {
      var valid = true;
      var nodes = FocusState.foldersOf(
        newSections[newSectionIndex].entries,
        library,
      );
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
    _reselect(
      state.copyWith(
        sections: newSections,
        library: library,
        sectionIndex: newSectionIndex,
        folderPath: actualPath,
      ),
      oldId,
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
    return folder is CatalogFolder && _open(folder);
  }

  /// The dock's Library button: the "All software" grid, as its tile opens it.
  /// B comes back to the element it was opened from.
  bool openLibrary() {
    final library = state.library;
    if (library == null) return false;
    final from = (
      region: state.region,
      path: state.folderPath,
      tile: state.selectedNode?.id,
    );
    state = state.copyWith(folderPath: const []);
    _open(library);
    _libraryFrom = from;
    return true;
  }

  /// Where [openLibrary] was asked from; null when its tile opened it.
  ({FocusRegion region, List<String> path, String? tile})? _libraryFrom;

  bool _open(CatalogFolder folder) {
    _libraryFrom = null;
    final remembered = state.rememberedSelectionByPath;
    final path = [...state.folderPath, folder.id];
    final key = '/${path.join('/')}';
    final wanted = remembered[key];
    final index = folder.children.indexWhere((node) => node.id == wanted);
    state = state.copyWith(
      folderPath: path,
      libraryFilter: LibraryFilter.all,
      librarySort: LibrarySort.defaultOrder,
      libraryQuery: '',
      tileIndex: index < 0 ? 0 : index,
      region: FocusRegion.tiles,
    );
    return true;
  }

  bool back() {
    if (state.folderPath.isEmpty) {
      if (state.region == FocusRegion.dock) {
        state = state.copyWith(region: FocusRegion.tiles);
        return true;
      }
      return false;
    }
    final folderId = state.folderPath.last;
    final remembered = {...state.rememberedSelectionByPath};
    final selected = state.selectedNode;
    if (selected != null) remembered[state.catalogPath] = selected.id;
    final from = _libraryFrom;
    _libraryFrom = null;
    var parent = state.copyWith(
      folderPath:
          from?.path ??
          state.folderPath.sublist(0, state.folderPath.length - 1),
      libraryFilter: LibraryFilter.all,
      librarySort: LibrarySort.defaultOrder,
      libraryQuery: '',
      rememberedSelectionByPath: remembered,
      region: from?.region ?? FocusRegion.tiles,
    );
    if (parent.isFolderOpen && parent.currentFolder == null) {
      // The folder it was opened from went away meanwhile.
      parent = parent.copyWith(folderPath: const []);
    }
    // The parent may be the root row, where a retained session shifts the
    // tiles by one: look the folder up in the composed view.
    final wanted = from?.tile ?? folderId;
    final index = parent.currentEntries.indexWhere((node) => node.id == wanted);
    state = parent.copyWith(tileIndex: index < 0 ? 0 : index);
    return true;
  }

  bool down() {
    if (state.region == FocusRegion.tiles) {
      // Inside a folder the tiles form a grid: down moves one row down. The
      // dock is hidden there, so the last row is a stop.
      if (state.isFolderOpen) {
        return _gridLine(1);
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
    return state.isFolderOpen && _gridLine(-1);
  }

  final _column = KeptPlace();

  /// One line up or down the grid, in the same column: a shorter last line
  /// gives its last tile, and the way back returns to the column.
  bool _gridLine(int direction) {
    final last = state.currentEntries.length - 1;
    final columns = state.tilesPerRow;
    final line = state.tileIndex ~/ columns + direction;
    if (last < 0 || line < 0 || line > last ~/ columns) return false;
    final column = _column.of(state, state.tileIndex % columns);
    state = state.copyWith(tileIndex: math.min(line * columns + column, last));
    _column.keep(state, column);
    return true;
  }

  /// Touch: puts the cursor on tile [index] of the current view. False when
  /// it already was there or [index] is out of range.
  bool selectTile(int index) {
    if (index < 0 || index >= state.currentEntries.length) return false;
    if (state.isTilesRegion && state.tileIndex == index) return false;
    state = state.copyWith(region: FocusRegion.tiles, tileIndex: index);
    return true;
  }

  /// Touch: puts the cursor on dock button [index].
  bool selectDock(int index) {
    if (index < 0 || index >= state.dock.length) return false;
    if (state.isDockRegion && state.dockIndex == index) return false;
    state = state.copyWith(region: FocusRegion.dock, dockIndex: index);
    return true;
  }

  /// Columns of the open-folder grid, published by the layout that renders it.
  /// Idempotent: the layout may call it on every frame.
  void setTilesPerRow(int columns) {
    if (columns < 1 || columns == state.tilesPerRow) return;
    state = state.copyWith(tilesPerRow: columns);
  }

  /// In the "All software" grid, moves its filter [step] (±1) along, skipping
  /// the empty ones, and puts the cursor on the first tile. False outside the
  /// grid or when no other filter has anything (for the boundary sound).
  bool cycleLibraryFilter(int step) {
    final folder = state.currentFolder;
    if (folder is! AllSoftwareFolder) return false;
    final next = state.libraryFilter.step(
      step,
      folder.children.cast<CatalogApplication>(),
    );
    if (next == state.libraryFilter) return false;
    state = state.copyWith(
      libraryFilter: next,
      tileIndex: 0,
      region: FocusRegion.tiles,
    );
    return true;
  }

  /// In the "All software" grid, cycles its sort order and puts the cursor on
  /// the first tile. False outside the grid.
  bool cycleLibrarySort() {
    if (state.currentFolder is! AllSoftwareFolder) return false;
    final next = state.librarySort.next();
    if (next == state.librarySort) return false;
    state = state.copyWith(
      librarySort: next,
      tileIndex: 0,
      region: FocusRegion.tiles,
    );
    return true;
  }

  /// In the "All software" grid, sets the title search query and puts the
  /// cursor on the first tile. False outside the grid or when unchanged.
  bool setLibraryQuery(String query) {
    if (state.currentFolder is! AllSoftwareFolder) return false;
    final normalized = query.trim();
    if (normalized == state.libraryQuery) return false;
    state = state.copyWith(
      libraryQuery: normalized,
      tileIndex: 0,
      region: FocusRegion.tiles,
    );
    return true;
  }

  /// Moves up by [rows] rows inside an open folder grid.
  bool pageUp([int rows = 3]) {
    if (state.region != FocusRegion.tiles || !state.isFolderOpen) return false;
    if (state.currentEntries.isEmpty || state.tileIndex == 0) return false;
    final step = math.max(1, rows) * state.tilesPerRow;
    final next = math.max(0, state.tileIndex - step);
    if (next == state.tileIndex) return false;
    state = state.copyWith(tileIndex: next);
    return true;
  }

  /// Moves down by [rows] rows inside an open folder grid.
  bool pageDown([int rows = 3]) {
    if (state.region != FocusRegion.tiles || !state.isFolderOpen) return false;
    final length = state.currentEntries.length;
    if (length == 0) return false;
    final lastIndex = length - 1;
    if (state.tileIndex >= lastIndex) return false;
    final step = math.max(1, rows) * state.tilesPerRow;
    final next = math.min(lastIndex, state.tileIndex + step);
    if (next == state.tileIndex) return false;
    state = state.copyWith(tileIndex: next);
    return true;
  }

  bool selectSection(int index) {
    if (index < 0 || index >= state.sections.length) return false;
    if (index == state.sectionIndex &&
        state.region == FocusRegion.tiles &&
        !state.isFolderOpen) {
      return false;
    }
    _showSection(index);
    return true;
  }

  /// The row of a section, from its first tile. An open folder belongs to the
  /// section it was opened in: it closes.
  void _showSection(int index) => state = state.copyWith(
    sectionIndex: index,
    folderPath: const [],
    libraryFilter: LibraryFilter.all,
    librarySort: LibrarySort.defaultOrder,
    libraryQuery: '',
    tileIndex: 0,
    region: FocusRegion.tiles,
  );

  bool nextSection() {
    if (state.sections.length < 2) return false;
    _showSection((state.sectionIndex + 1) % state.sections.length);
    return true;
  }

  bool previousSection() {
    if (state.sections.length < 2) return false;
    final len = state.sections.length;
    _showSection((state.sectionIndex - 1 + len) % len);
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

/// The dock's buttons: the Steam one only where Big Picture can open, the
/// Desktop one only where a desktop session exists and `show_desktop_button`
/// keeps it.
final dockProvider = Provider<List<DockAction>>((ref) {
  final shown = ref.watch(
    settingsProvider.select((settings) => settings.home.showDesktopButton),
  );
  final available = ref.watch(desktopModeAvailableProvider).value ?? false;
  final desktop = shown && available;
  final steam = ref.watch(bigPictureProvider.select((s) => s.value != null));
  if (!desktop && !steam) return kDefaultDock;
  return [
    for (final action in kDefaultDock) ...[
      if (action == DockAction.power) ...[
        if (steam) DockAction.bigPicture,
        if (desktop) DockAction.desktop,
      ],
      action,
    ],
  ];
});
