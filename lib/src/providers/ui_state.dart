// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../input/binding.dart';
import '../ui/focus_state.dart';
import '../ui/overlay_menu.dart';
import '../ui/settings_page.dart';
import 'config_providers.dart';
import 'input_providers.dart';

// --- Home-grid focus --------------------------------------------------------

final focusProvider =
    NotifierProvider<FocusNotifier, FocusState>(FocusNotifier.new);

class FocusNotifier extends Notifier<FocusState> {
  @override
  FocusState build() => FocusState(sections: ref.watch(sectionsProvider));

  void left() {
    if (state.region == FocusRegion.tiles) {
      if (state.tileIndex > 0) {
        state = state.copyWith(tileIndex: state.tileIndex - 1);
      }
    } else if (state.dockIndex > 0) {
      state = state.copyWith(dockIndex: state.dockIndex - 1);
    }
  }

  void right() {
    if (state.region == FocusRegion.tiles) {
      final n = state.currentSection?.entries.length ?? 0;
      if (state.tileIndex < n - 1) {
        state = state.copyWith(tileIndex: state.tileIndex + 1);
      }
    } else if (state.dockIndex < state.dock.length - 1) {
      state = state.copyWith(dockIndex: state.dockIndex + 1);
    }
  }

  void down() {
    if (state.region == FocusRegion.tiles) {
      state = state.copyWith(region: FocusRegion.dock);
    }
  }

  void up() {
    if (state.region == FocusRegion.dock) {
      state = state.copyWith(region: FocusRegion.tiles);
    }
  }

  /// L/R shoulders or +/- : change section, keeping tile selection valid.
  void nextSection() {
    if (state.sections.length < 2) return;
    state = state.copyWith(
      sectionIndex: (state.sectionIndex + 1) % state.sections.length,
      tileIndex: 0,
      region: FocusRegion.tiles,
    );
  }

  void previousSection() {
    if (state.sections.length < 2) return;
    final len = state.sections.length;
    state = state.copyWith(
      sectionIndex: (state.sectionIndex - 1 + len) % len,
      tileIndex: 0,
      region: FocusRegion.tiles,
    );
  }
}

// --- Settings-screen navigation ---------------------------------------------

final settingsNavProvider =
    NotifierProvider<SettingsNavNotifier, SettingsNavState>(
        SettingsNavNotifier.new);

class SettingsNavNotifier extends Notifier<SettingsNavState> {
  @override
  SettingsNavState build() => const SettingsNavState();

  /// Resets navigation on entering the settings route.
  void enter() => state = const SettingsNavState();

  void up() {
    if (state.learning) return;
    if (state.onContent) {
      if (state.rowIndex > 0) state = state.copyWith(rowIndex: state.rowIndex - 1);
    } else if (state.categoryIndex > 0) {
      state = state.copyWith(categoryIndex: state.categoryIndex - 1, rowIndex: 0);
    }
  }

  void down() {
    if (state.learning) return;
    if (state.onContent) {
      if (state.rowIndex < state.category.rows.length - 1) {
        state = state.copyWith(rowIndex: state.rowIndex + 1);
      }
    } else if (state.categoryIndex < kSettingsSchema.length - 1) {
      state = state.copyWith(categoryIndex: state.categoryIndex + 1, rowIndex: 0);
    }
  }

  /// Right (or A on a category) moves focus into the rows pane.
  void intoContent() {
    if (state.learning || state.onContent) return;
    state = state.copyWith(onContent: true, rowIndex: 0);
  }

  /// Left (or B in the rows pane) moves focus back to the sidebar.
  void backToSidebar() {
    if (state.learning || !state.onContent) return;
    state = state.copyWith(onContent: false);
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

/// Live values shown on the settings screen (Guide binding + gamepad count),
/// resolved from config and the device stream rather than held in nav state.
final settingsViewProvider = Provider<SettingsView>((ref) {
  return SettingsView(
    guideBinding: Binding.decode(ref.watch(settingsProvider).guideBinding),
    gamepadCount: ref.watch(gamepadCountProvider),
  );
});

// --- Pause overlay ----------------------------------------------------------

/// Pause overlay selection: null == hidden, else the highlighted choice (§5.5).
final overlayProvider =
    NotifierProvider<OverlayNotifier, OverlayChoice?>(OverlayNotifier.new);

class OverlayNotifier extends Notifier<OverlayChoice?> {
  @override
  OverlayChoice? build() => null;

  void show([OverlayChoice choice = OverlayChoice.resume]) => state = choice;
  void hide() => state = null;

  /// Moves the highlight up/down through the overlay options, wrapping.
  void move(int delta) {
    const order = OverlayMenu.order;
    final current = state ?? OverlayChoice.resume;
    final idx = (order.indexOf(current) + delta + order.length) % order.length;
    state = order[idx];
  }
}

// --- Transient toast --------------------------------------------------------

/// A transient status message shown above every route; auto-clears after 4s.
final toastProvider =
    NotifierProvider<ToastNotifier, String?>(ToastNotifier.new);

class ToastNotifier extends Notifier<String?> {
  Timer? _timer;

  @override
  String? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void show(String message) {
    state = message;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 4), () {
      if (state == message) state = null;
    });
  }
}
