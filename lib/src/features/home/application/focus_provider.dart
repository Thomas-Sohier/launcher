// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';

import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

// --- Home-grid focus --------------------------------------------------------

final focusProvider =
    NotifierProvider<FocusNotifier, FocusState>(FocusNotifier.new);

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
    // Conserve et borne les index actuels pour éviter tout saut de sélection inopiné
    final newSectionIndex = state.sectionIndex.clamp(0, newSections.length - 1);
    final maxTiles = newSections[newSectionIndex].entries.length;
    final newTileIndex =
        maxTiles > 0 ? state.tileIndex.clamp(0, maxTiles - 1) : 0;

    state = state.copyWith(
      sections: newSections,
      sectionIndex: newSectionIndex,
      tileIndex: newTileIndex,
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
      final n = state.currentSection?.entries.length ?? 0;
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

  bool down() {
    if (state.region == FocusRegion.tiles) {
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
    return false;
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
