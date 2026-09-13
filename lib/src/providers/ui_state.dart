// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/config/config_model.dart';

import '../input/binding.dart';
import '../ui/focus_state.dart';
import '../ui/overlay_menu.dart';
import '../ui/settings_page.dart';
import 'config_providers.dart';
import 'input_providers.dart';

// --- Home-grid focus --------------------------------------------------------

final focusProvider = NotifierProvider<FocusNotifier, FocusState>(FocusNotifier.new);

class FocusNotifier extends Notifier<FocusState> {
  @override
  FocusState build() {
    // Écoute dynamique des sections sans réinitialiser la position du curseur
    ref.listen(sectionsProvider, (_, nextSections) {
      _updateSections(nextSections);
    });

    return FocusState(sections: ref.read(sectionsProvider));
  }

  void _updateSections(List<MenuSection> newSections) {
    if (newSections.isEmpty) {
      state = state.copyWith(sections: const [], sectionIndex: 0, tileIndex: 0);
      return;
    }
    // Conserve et borne les index actuels pour éviter tout saut de sélection inopiné
    final newSectionIndex = state.sectionIndex.clamp(0, newSections.length - 1);
    final maxTiles = newSections[newSectionIndex].entries.length;
    final newTileIndex = maxTiles > 0 ? state.tileIndex.clamp(0, maxTiles - 1) : 0;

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

// --- Settings-screen navigation ---------------------------------------------

final settingsNavProvider = NotifierProvider<SettingsNavNotifier, SettingsNavState>(SettingsNavNotifier.new);

class SettingsNavNotifier extends Notifier<SettingsNavState> {
  @override
  SettingsNavState build() => const SettingsNavState();

  void enter() => state = const SettingsNavState();

  bool up() {
    if (state.learning) return false;
    if (state.onContent) {
      if (state.rowIndex > 0) {
        state = state.copyWith(rowIndex: state.rowIndex - 1);
        return true;
      }
    } else if (state.categoryIndex > 0) {
      state = state.copyWith(categoryIndex: state.categoryIndex - 1, rowIndex: 0);
      return true;
    }
    return false;
  }

  bool down() {
    if (state.learning) return false;
    if (state.onContent) {
      if (state.rowIndex < state.category.rows.length - 1) {
        state = state.copyWith(rowIndex: state.rowIndex + 1);
        return true;
      }
    } else if (state.categoryIndex < kSettingsSchema.length - 1) {
      state = state.copyWith(categoryIndex: state.categoryIndex + 1, rowIndex: 0);
      return true;
    }
    return false;
  }

  bool intoContent() {
    if (state.learning || state.onContent) return false;
    state = state.copyWith(onContent: true, rowIndex: 0);
    return true;
  }

  bool backToSidebar() {
    if (state.learning || !state.onContent) return false;
    state = state.copyWith(onContent: false);
    return true;
  }

  void nextCategory() {
    if (state.learning) return;
    state = state.copyWith(
      categoryIndex: (state.categoryIndex + 1) % kSettingsSchema.length,
      rowIndex: 0,
    );
  }

  void previousCategory() {
    if (state.learning) return;
    final len = kSettingsSchema.length;
    state = state.copyWith(
      categoryIndex: (state.categoryIndex - 1 + len) % len,
      rowIndex: 0,
    );
  }

  void setLearning(bool v) => state = state.copyWith(learning: v);
}

/// Valeurs dynamiques pour l'écran de réglages.
/// Filtré par .select() : ignore les modifications des autres réglages.
final settingsViewProvider = Provider<SettingsView>((ref) {
  final rawGuide = ref.watch(settingsProvider.select((s) => s.guideBinding));
  final gamepadCount = ref.watch(gamepadCountProvider);

  Binding guideBinding;
  try {
    guideBinding = Binding.decode(rawGuide);
  } catch (e) {
    developer.log('Invalid guide binding in settingsViewProvider: "$rawGuide"', name: 'SettingsView');
    guideBinding = Binding.defaultGuide;
  }

  return SettingsView(
    guideBinding: guideBinding,
    gamepadCount: gamepadCount,
  );
});

// --- Pause overlay ----------------------------------------------------------

final overlayProvider = NotifierProvider<OverlayNotifier, OverlayChoice?>(OverlayNotifier.new);

class OverlayNotifier extends Notifier<OverlayChoice?> {
  @override
  OverlayChoice? build() => null;

  void show([OverlayChoice choice = OverlayChoice.resume]) => state = choice;
  void hide() => state = null;

  void move(int delta) {
    const order = OverlayMenu.order;
    final current = state ?? OverlayChoice.resume;
    final idx = (order.indexOf(current) + delta + order.length) % order.length;
    state = order[idx];
  }
}

// --- Transient toast --------------------------------------------------------

final toastProvider = NotifierProvider<ToastNotifier, String?>(ToastNotifier.new);

class ToastNotifier extends Notifier<String?> {
  Timer? _timer;

  @override
  String? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void show(String message) {
    _timer?.cancel();
    state = message;
    _timer = Timer(const Duration(seconds: 4), () {
      if (state == message) state = null;
    });
  }

  void clear() {
    _timer?.cancel();
    state = null;
  }
}
