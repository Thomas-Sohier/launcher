// Navigation state for the unified Game Configuration page (Global & Per-game).

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

/// Which scope the single reusable Game Configuration page is editing.
@immutable
sealed class GameConfigMode {
  const GameConfigMode();

  bool get isGlobal => this is GlobalGameConfig;
  CatalogApplication? get game => switch (this) {
    GlobalGameConfig() => null,
    PerGameConfig(:final game) => game,
  };
}

final class GlobalGameConfig extends GameConfigMode {
  const GlobalGameConfig();

  @override
  bool operator ==(Object other) => other is GlobalGameConfig;

  @override
  int get hashCode => runtimeType.hashCode;
}

final class PerGameConfig extends GameConfigMode {
  const PerGameConfig(this.game);

  @override
  final CatalogApplication game;

  @override
  bool operator ==(Object other) =>
      other is PerGameConfig && other.game.id == game.id;

  @override
  int get hashCode => Object.hash(runtimeType, game.id);
}

@immutable
class GameConfigNavState {
  const GameConfigNavState({
    this.mode = const GlobalGameConfig(),
    this.categoryIndex = 0,
    this.rowIndex = 0,
    this.onContent = false,
    this.returnToSettings = false,
  });

  final GameConfigMode mode;
  final int categoryIndex;
  final int rowIndex;

  /// True when the cursor is inside the active category's content pane; false
  /// when focus is on the left category sidebar.
  final bool onContent;

  /// True when opened from System Settings (B returns to Settings); false when
  /// opened from a game tile's Options menu (B returns to Home with the game
  /// tile focused).
  final bool returnToSettings;

  GameConfigNavState copyWith({
    GameConfigMode? mode,
    int? categoryIndex,
    int? rowIndex,
    bool? onContent,
    bool? returnToSettings,
  }) => GameConfigNavState(
    mode: mode ?? this.mode,
    categoryIndex: categoryIndex ?? this.categoryIndex,
    rowIndex: rowIndex ?? this.rowIndex,
    onContent: onContent ?? this.onContent,
    returnToSettings: returnToSettings ?? this.returnToSettings,
  );

  @override
  bool operator ==(Object other) =>
      other is GameConfigNavState &&
      other.mode == mode &&
      other.categoryIndex == categoryIndex &&
      other.rowIndex == rowIndex &&
      other.onContent == onContent &&
      other.returnToSettings == returnToSettings;

  @override
  int get hashCode =>
      Object.hash(mode, categoryIndex, rowIndex, onContent, returnToSettings);
}

final gameConfigNavProvider =
    NotifierProvider<GameConfigNavNotifier, GameConfigNavState>(
      GameConfigNavNotifier.new,
    );

/// Visible sidebar categories for the current scope and hardware support.
final gameConfigCategoriesProvider = Provider<List<GameConfigCategory>>((ref) {
  final isGlobal = ref.watch(
    gameConfigNavProvider.select((n) => n.mode.isGlobal),
  );
  final includeControllerProfile = ref
      .watch(controllerProfilePortProvider)
      .isSupported;
  return buildGameConfigCategories(
    includeResetAll: !isGlobal,
    includeControllerProfile: includeControllerProfile,
  );
});

/// Currently active category, safely clamped to [gameConfigCategoriesProvider].
final gameConfigActiveCategoryProvider = Provider<GameConfigCategory>((ref) {
  final categories = ref.watch(gameConfigCategoriesProvider);
  final index = ref.watch(gameConfigNavProvider.select((n) => n.categoryIndex));
  return categories[index.clamp(0, categories.length - 1)];
});

/// Dynamic ordered items shown in the active category of the current mode.
final gameConfigCategoryItemsProvider = Provider<List<GameConfigItem>>((ref) {
  final mode = ref.watch(gameConfigNavProvider.select((n) => n.mode));
  final category = ref.watch(gameConfigActiveCategoryProvider);
  final missing = ref.watch(missingEnhancementsProvider);
  final includeControllerProfile = ref
      .watch(controllerProfilePortProvider)
      .isSupported;
  final completeMode = ref.watch(
    settingsProvider.select((s) => s.quickMenuComplete),
  );
  final game = mode.game;
  final effectiveGyro = ref.watch(
    controllerProfilesProvider.select(
      (p) => game == null
          ? (p.global.gyro ?? GyroConfig.off)
          : (p.forApp(game.id).gyro ?? p.global.gyro ?? GyroConfig.off),
    ),
  );
  return buildGameConfigCategoryItems(
    category,
    includeResetAll: !mode.isGlobal,
    missing: missing,
    gameSource: game?.source.kind,
    includeControllerProfile: includeControllerProfile,
    includeGyroFallbackDetails: effectiveGyro.isFallback,
    completeMode: completeMode,
  );
});

/// Dynamic ordered items across all visible categories in the current mode,
/// filtered by detected enhancement systems and the selected game's source.
final gameConfigItemsProvider = Provider<List<GameConfigItem>>((ref) {
  final mode = ref.watch(gameConfigNavProvider.select((n) => n.mode));
  final missing = ref.watch(missingEnhancementsProvider);
  final includeControllerProfile = ref
      .watch(controllerProfilePortProvider)
      .isSupported;
  final completeMode = ref.watch(
    settingsProvider.select((s) => s.quickMenuComplete),
  );
  final game = mode.game;
  final effectiveGyro = ref.watch(
    controllerProfilesProvider.select(
      (p) => game == null
          ? (p.global.gyro ?? GyroConfig.off)
          : (p.forApp(game.id).gyro ?? p.global.gyro ?? GyroConfig.off),
    ),
  );
  return buildGameConfigItems(
    includeResetAll: !mode.isGlobal,
    missing: missing,
    gameSource: game?.source.kind,
    includeControllerProfile: includeControllerProfile,
    includeGyroFallbackDetails: effectiveGyro.isFallback,
    completeMode: completeMode,
  );
});

/// Per-option obstacle reasons for the game open in Per-game mode.
final gameConfigObstaclesProvider = FutureProvider.autoDispose
    .family<ValueMap<String, String>, CatalogApplication>((ref, game) async {
      final session = ref.read(enhancementSessionProvider);
      final profiles = await ref.read(perfProfilesProvider.future);
      final missing = ref.watch(missingEnhancementsProvider);
      final effective = profiles.effectiveFor(game.id);
      final values = EnhancementValues(effective.enhancements);
      final items = buildGameConfigCategoryItems(
        GameConfigCategory.graphics,
        includeResetAll: true,
        missing: missing,
        gameSource: game.source.kind,
        includeControllerProfile: ref
            .read(controllerProfilePortProvider)
            .isSupported,
      );
      final obstacles = <String, String>{};
      for (final item in items) {
        if (item is! GameConfigEnhancementItem) continue;
        final reason = await session.obstacleForApplication(
          item.option,
          game,
          values,
        );
        if (reason != null) {
          obstacles[item.option.key] = reason;
        }
      }
      return ValueMap(obstacles);
    });

class GameConfigNavNotifier extends Notifier<GameConfigNavState> {
  @override
  GameConfigNavState build() => const GameConfigNavState();

  // Read source providers directly rather than derived providers that watch
  // `gameConfigNavProvider`, avoiding any Riverpod circular dependency.
  List<GameConfigCategory> _categories(GameConfigMode mode) =>
      buildGameConfigCategories(
        includeResetAll: !mode.isGlobal,
        includeControllerProfile: ref
            .read(controllerProfilePortProvider)
            .isSupported,
      );

  List<GameConfigItem> _itemsFor(
    GameConfigMode mode,
    GameConfigCategory category,
  ) {
    final missing = ref.read(missingEnhancementsProvider);
    final includeControllerProfile = ref
        .read(controllerProfilePortProvider)
        .isSupported;
    final completeMode = ref.read(
      settingsProvider.select((s) => s.quickMenuComplete),
    );
    final game = mode.game;
    final effectiveGyro = ref.read(
      controllerProfilesProvider.select(
        (p) => game == null
            ? (p.global.gyro ?? GyroConfig.off)
            : (p.forApp(game.id).gyro ?? p.global.gyro ?? GyroConfig.off),
      ),
    );
    return buildGameConfigCategoryItems(
      category,
      includeResetAll: !mode.isGlobal,
      missing: missing,
      gameSource: game?.source.kind,
      includeControllerProfile: includeControllerProfile,
      includeGyroFallbackDetails: effectiveGyro.isFallback,
      completeMode: completeMode,
    );
  }

  List<GameConfigItem> get _activeItems {
    final categories = _categories(state.mode);
    final catIndex = state.categoryIndex.clamp(0, categories.length - 1);
    return _itemsFor(state.mode, categories[catIndex]);
  }

  void openGlobal({bool returnToSettings = true}) {
    state = GameConfigNavState(returnToSettings: returnToSettings);
  }

  void openForGame(CatalogApplication game) {
    state = GameConfigNavState(mode: PerGameConfig(game));
  }

  bool enterContent() {
    if (state.onContent) return false;
    final items = _activeItems;
    if (items.isEmpty) return false;
    state = state.copyWith(
      onContent: true,
      rowIndex: state.rowIndex.clamp(0, items.length - 1),
    );
    return true;
  }

  bool leaveContent() {
    if (!state.onContent) return false;
    state = state.copyWith(onContent: false);
    return true;
  }

  bool up() {
    if (!state.onContent) {
      if (state.categoryIndex <= 0) return false;
      state = state.copyWith(
        categoryIndex: state.categoryIndex - 1,
        rowIndex: 0,
      );
      return true;
    }
    if (state.rowIndex <= 0) return false;
    final maxIndex = _activeItems.length - 1;
    state = state.copyWith(rowIndex: (state.rowIndex - 1).clamp(0, maxIndex));
    return true;
  }

  bool down() {
    if (!state.onContent) {
      final maxCategory = _categories(state.mode).length - 1;
      if (state.categoryIndex >= maxCategory) return false;
      state = state.copyWith(
        categoryIndex: state.categoryIndex + 1,
        rowIndex: 0,
      );
      return true;
    }
    final maxIndex = _activeItems.length - 1;
    if (maxIndex < 0 || state.rowIndex >= maxIndex) return false;
    state = state.copyWith(rowIndex: state.rowIndex + 1);
    return true;
  }

  bool pageUp([int step = 5]) {
    if (!state.onContent) return up();
    if (state.rowIndex <= 0) return false;
    state = state.copyWith(rowIndex: (state.rowIndex - step).clamp(0, 9999));
    return true;
  }

  bool pageDown([int step = 5]) {
    if (!state.onContent) return down();
    final maxIndex = _activeItems.length - 1;
    if (maxIndex < 0 || state.rowIndex >= maxIndex) return false;
    state = state.copyWith(
      rowIndex: (state.rowIndex + step).clamp(0, maxIndex),
    );
    return true;
  }

  bool nextCategory() {
    final categories = _categories(state.mode);
    final current = state.categoryIndex.clamp(0, categories.length - 1);
    if (current >= categories.length - 1) return false;
    state = state.copyWith(categoryIndex: current + 1, rowIndex: 0);
    return true;
  }

  bool previousCategory() {
    final categories = _categories(state.mode);
    final current = state.categoryIndex.clamp(0, categories.length - 1);
    if (current <= 0) return false;
    state = state.copyWith(categoryIndex: current - 1, rowIndex: 0);
    return true;
  }

  bool selectCategory(int index, {bool enter = false}) {
    final categories = _categories(state.mode);
    if (index < 0 || index >= categories.length) return false;
    if (index == state.categoryIndex && state.onContent == enter) return false;
    state = state.copyWith(
      categoryIndex: index,
      rowIndex: index == state.categoryIndex ? state.rowIndex : 0,
      onContent: enter ? true : state.onContent,
    );
    return true;
  }

  bool selectRow(int index) {
    final maxIndex = _activeItems.length - 1;
    if (maxIndex < 0 || index < 0 || index > maxIndex) return false;
    if (state.onContent && index == state.rowIndex) return false;
    state = state.copyWith(onContent: true, rowIndex: index);
    return true;
  }

  /// Moves focus directly to [target] inside whichever visible category owns
  /// it, returning the row index within that category (or -1 if not found).
  int focusItem(bool Function(GameConfigItem item) predicate) {
    final categories = _categories(state.mode);
    for (var c = 0; c < categories.length; c++) {
      final items = _itemsFor(state.mode, categories[c]);
      final row = items.indexWhere(predicate);
      if (row >= 0) {
        state = state.copyWith(
          categoryIndex: c,
          rowIndex: row,
          onContent: true,
        );
        return row;
      }
    }
    return -1;
  }
}
