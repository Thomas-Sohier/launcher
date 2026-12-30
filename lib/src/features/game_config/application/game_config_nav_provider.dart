// Navigation state for the unified Game Configuration page (Global & Per-game).

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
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
      other is PerGameConfig && other.game == game;

  @override
  int get hashCode => Object.hash(runtimeType, game);
}

/// Where the cursor is. The embedded page draws the categories as tabs above
/// the rows, the full-screen one as a sidebar.
enum GameConfigArea { scope, fullScreen, categories, content }

@immutable
class GameConfigNavState {
  const GameConfigNavState({
    this.mode = const GlobalGameConfig(),
    this.categoryIndex = 0,
    this.rowIndex = 0,
    this.area = GameConfigArea.categories,
  });

  final GameConfigMode mode;
  final int categoryIndex;
  final int rowIndex;
  final GameConfigArea area;

  /// The cursor is on a row of the active category.
  bool get onContent => area == GameConfigArea.content;

  GameConfigNavState copyWith({
    GameConfigMode? mode,
    int? categoryIndex,
    int? rowIndex,
    GameConfigArea? area,
  }) => GameConfigNavState(
    mode: mode ?? this.mode,
    categoryIndex: categoryIndex ?? this.categoryIndex,
    rowIndex: rowIndex ?? this.rowIndex,
    area: area ?? this.area,
  );

  @override
  bool operator ==(Object other) =>
      other is GameConfigNavState &&
      other.mode == mode &&
      other.categoryIndex == categoryIndex &&
      other.rowIndex == rowIndex &&
      other.area == area;

  @override
  int get hashCode => Object.hash(mode, categoryIndex, rowIndex, area);
}

final gameConfigNavProvider =
    NotifierProvider<GameConfigNavNotifier, GameConfigNavState>(
      GameConfigNavNotifier.new,
    );

/// Games offered in the scope strip: the whole catalogue, latest played first,
/// plus the open one when the catalogue does not list it (any more).
final gameConfigScopesProvider = Provider<List<CatalogApplication>>((ref) {
  final open = ref.watch(gameConfigNavProvider.select((n) => n.mode.game));
  return gameConfigScopes(
    ref.watch(catalogApplicationsProvider),
    ref.watch(launchOrderProvider),
    open: open,
  );
});

List<CatalogApplication> gameConfigScopes(
  List<CatalogApplication> catalog,
  List<String> recent, {
  CatalogApplication? open,
}) {
  final byId = <String, CatalogApplication>{
    for (final game in catalog.reversed) game.id: game,
  };
  final listed = byRecency([
    for (final game in catalog)
      if (identical(byId[game.id], game)) game,
  ], recent);
  return ValueList([
    if (open != null && !byId.containsKey(open.id)) open,
    ...listed,
  ]);
}

typedef _Read = T Function<T>(ProviderListenable<T> provider);

/// Overrides of one game, with what the global profile says instead.
final gameConfigOverridesProvider = Provider.autoDispose
    .family<List<GameConfigOverrideEntry>, String>(
      (ref, gameId) => _overrides(ref.watch, gameId),
    );

List<GameConfigOverrideEntry> _overrides(_Read read, String gameId) {
  final perf = read(perfProfilesProvider).value ?? PerfProfiles.empty;
  final controllers = read(controllerProfilesProvider);
  return buildGameConfigOverrides(
    gameOverride: perf.apps[gameId],
    controllerOverride: controllers.apps[gameId],
    strings: read(stringsProvider),
    gyroCapabilities: read(controllerProfilePortProvider).gyroCapabilities,
    globalPerf: perf.activeGlobal,
    globalController: controllers.global,
    globalTarget: read(globalTargetGamepadProvider),
  );
}

List<GameConfigCategory> _categoriesOf(_Read read, GameConfigMode mode) =>
    buildGameConfigCategories(
      includeResetAll: !mode.isGlobal,
      includeControllerProfile: read(controllerProfilePortProvider).isSupported,
    );

/// The rows of [category]: the same list for the cursor and for the page.
List<GameConfigItem> _itemsOf(
  _Read read,
  GameConfigMode mode,
  GameConfigCategory category,
) {
  final game = mode.game;
  final port = read(controllerProfilePortProvider);
  final gyro = read(
    controllerProfilesProvider.select((p) => p.gyroFor(game?.id)),
  );
  final (
    :autoTdpActive,
    :gpuManual,
    :vramManual,
    :filter,
    :enhancements,
  ) = read(
    perfProfilesProvider.select((async) {
      final profiles = async.value ?? PerfProfiles.empty;
      final effective = game == null
          ? profiles.activeGlobal
          : profiles.effectiveFor(game.id);
      return (
        autoTdpActive: effective.autoTdpEnabled == true,
        gpuManual: effective.gpuClockMhz != null,
        vramManual: effective.vramLimitMb != null && effective.vramLimitMb! > 0,
        filter: effective.scalingFilter,
        enhancements: EnhancementValues(effective.enhancements),
      );
    }),
  );
  final gpuMinSupported = read(
    gameConfigMachineProvider.select((m) => m.gpuClockBounds != null),
  );
  final shownFilter =
      filter ?? read(perfMenuProvider.select((m) => m.display.scalingFilter));
  return buildGameConfigCategoryItems(
    category,
    includeResetAll: !mode.isGlobal,
    missing: read(missingEnhancementsProvider),
    enhancements: enhancements,
    gameSource: game?.source.kind,
    gameLaunchSpec: game?.launchSpec,
    includeControllerProfile: port.isSupported,
    includeGyroFallbackDetails: gyro.isFallback,
    gyroMode: gyro.mode,
    gyroCapabilities: port.gyroCapabilities,
    autoTdpActive: autoTdpActive,
    gpuManual: gpuManual,
    gpuMinSupported: gpuMinSupported,
    vramManual: vramManual,
    sharpnessApplies:
        shownFilter == ScalingFilter.fsr || shownFilter == ScalingFilter.nis,
    overrides: game == null || category != GameConfigCategory.summary
        ? const []
        : _overrides(read, game.id),
  );
}

/// Visible categories for the current scope and hardware support.
final gameConfigCategoriesProvider = Provider<List<GameConfigCategory>>(
  (ref) => _categoriesOf(
    ref.watch,
    ref.watch(gameConfigNavProvider.select((n) => n.mode)),
  ),
);

/// Currently active category, safely clamped to [gameConfigCategoriesProvider].
final gameConfigActiveCategoryProvider = Provider<GameConfigCategory>((ref) {
  final categories = ref.watch(gameConfigCategoriesProvider);
  final index = ref.watch(gameConfigNavProvider.select((n) => n.categoryIndex));
  return categories[index.clamp(0, categories.length - 1)];
});

/// Dynamic ordered items shown in the active category of the current mode.
final gameConfigCategoryItemsProvider = Provider<List<GameConfigItem>>(
  (ref) => _itemsOf(
    ref.watch,
    ref.watch(gameConfigNavProvider.select((n) => n.mode)),
    ref.watch(gameConfigActiveCategoryProvider),
  ),
);

/// The row the cursor is on; the list may have shrunk under it.
final gameConfigFocusedItemProvider = Provider<GameConfigItem?>((ref) {
  final (onContent, row) = ref.watch(
    gameConfigNavProvider.select((n) => (n.onContent, n.rowIndex)),
  );
  final items = ref.watch(gameConfigCategoryItemsProvider);
  if (!onContent || items.isEmpty) return null;
  return items[row.clamp(0, items.length - 1)];
});

/// Per-option obstacle reasons for the game open in Per-game mode.
final gameConfigObstaclesProvider = FutureProvider.autoDispose
    .family<ValueMap<String, String>, CatalogApplication>((ref, game) async {
      final session = ref.watch(enhancementSessionProvider);
      final missing = ref.watch(missingEnhancementsProvider);
      final includeControllerProfile = ref.watch(
        controllerProfilePortProvider.select((p) => p.isSupported),
      );
      final enhancements = ref.watch(
        perfProfilesProvider.select(
          (async) => async.hasValue
              ? ValueMap(async.requireValue.effectiveFor(game.id).enhancements)
              : null,
        ),
      );
      final Map<String, String> effectiveEnhancements;
      if (enhancements != null) {
        effectiveEnhancements = enhancements;
      } else {
        final profiles = await ref.read(perfProfilesProvider.future);
        if (!ref.mounted) return ValueMap(const {});
        effectiveEnhancements = profiles.effectiveFor(game.id).enhancements;
      }
      final values = EnhancementValues(effectiveEnhancements);
      final items = buildGameConfigCategoryItems(
        GameConfigCategory.graphics,
        includeResetAll: true,
        missing: missing,
        gameSource: game.source.kind,
        gameLaunchSpec: game.launchSpec,
        includeControllerProfile: includeControllerProfile,
      );
      final obstacles = <String, String>{};
      for (final item in items) {
        if (!ref.mounted) return ValueMap(const {});
        if (item is! GameConfigEnhancementItem) continue;
        final reason = await session.obstacleForApplication(
          item.option,
          game,
          values,
        );
        if (!ref.mounted) return ValueMap(const {});
        if (reason != null) {
          obstacles[item.option.key] = reason;
        }
      }
      return ValueMap(obstacles);
    });

class GameConfigNavNotifier extends Notifier<GameConfigNavState> {
  @override
  GameConfigNavState build() => const GameConfigNavState();

  // Source providers are read directly, never the derived ones above: those
  // watch this notifier, which would be a cycle.
  List<GameConfigCategory> _categories(GameConfigMode mode) =>
      _categoriesOf(ref.read, mode);

  List<GameConfigItem> _itemsFor(
    GameConfigMode mode,
    GameConfigCategory category,
  ) => _itemsOf(ref.read, mode, category);

  List<GameConfigItem> get _activeItems {
    final categories = _categories(state.mode);
    final catIndex = state.categoryIndex.clamp(0, categories.length - 1);
    return _itemsFor(state.mode, categories[catIndex]);
  }

  /// To call before the page is first drawn. While the home is covered nothing
  /// refreshes the catalogue: left out of date, it would be recomputed by the
  /// build of the scope strip, and notify the home in the middle of it.
  void prepare() => ref
    ..read(catalogApplicationsProvider)
    ..read(launchOrderProvider);

  void openGlobal() {
    state = const GameConfigNavState();
  }

  void openForGame(CatalogApplication game) {
    prepare();
    state = GameConfigNavState(mode: PerGameConfig(game));
  }

  /// Changes the scope and keeps the category and the place of the cursor;
  /// null is the global profile.
  bool selectScope(CatalogApplication? game) {
    final next = game == null ? const GlobalGameConfig() : PerGameConfig(game);
    if (next == state.mode) return false;
    final before = _categories(state.mode);
    final open = before[state.categoryIndex.clamp(0, before.length - 1)];
    final after = _categories(next);
    final index = after.indexOf(open);
    state = state.copyWith(
      mode: next,
      categoryIndex: index < 0 ? after.length - 1 : index,
      rowIndex: 0,
    );
    return true;
  }

  /// Puts the cursor in [area]; false when it already is there.
  bool focusArea(GameConfigArea area) {
    if (area == GameConfigArea.content) return enterContent();
    if (state.area == area) return false;
    if (area == GameConfigArea.scope) _scopeFrom = state.area;
    state = state.copyWith(area: area);
    return true;
  }

  /// Where the cursor was before it went up to the profiles.
  GameConfigArea _scopeFrom = GameConfigArea.content;

  /// Down from the profiles, back to the categories or the rows it came from.
  bool leaveScope() => _scopeFrom == GameConfigArea.categories
      ? focusArea(GameConfigArea.categories)
      : enterContent();

  bool enterContent() {
    if (state.onContent) return false;
    final items = _activeItems;
    if (items.isEmpty) return false;
    state = state.copyWith(
      area: GameConfigArea.content,
      rowIndex: state.rowIndex.clamp(0, items.length - 1),
    );
    return true;
  }

  bool up() {
    if (!state.onContent) return previousCategory();
    final maxIndex = _activeItems.length - 1;
    if (maxIndex < 0) return false;
    final row = state.rowIndex.clamp(0, maxIndex);
    if (row <= 0) return false;
    state = state.copyWith(rowIndex: row - 1);
    return true;
  }

  bool down() {
    if (!state.onContent) return nextCategory();
    final maxIndex = _activeItems.length - 1;
    if (state.rowIndex >= maxIndex) return false;
    state = state.copyWith(rowIndex: state.rowIndex + 1);
    return true;
  }

  bool pageUp([int step = 5]) {
    if (!state.onContent) return up();
    if (state.rowIndex <= 0) return false;
    final maxIndex = _activeItems.length - 1;
    if (maxIndex < 0) return false;
    state = state.copyWith(
      rowIndex: (state.rowIndex - step).clamp(0, maxIndex),
    );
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

  bool selectCategory(int index) {
    final categories = _categories(state.mode);
    if (index < 0 || index >= categories.length) return false;
    const area = GameConfigArea.categories;
    if (index == state.categoryIndex && area == state.area) return false;
    state = state.copyWith(
      categoryIndex: index,
      rowIndex: index == state.categoryIndex ? state.rowIndex : 0,
      area: area,
    );
    return true;
  }

  bool selectRow(int index) {
    final maxIndex = _activeItems.length - 1;
    if (maxIndex < 0 || index < 0 || index > maxIndex) return false;
    if (state.onContent && index == state.rowIndex) return false;
    state = state.copyWith(area: GameConfigArea.content, rowIndex: index);
    return true;
  }

  /// Moves focus directly to [target] inside whichever visible category owns
  /// it, returning the row index within that category (or -1 if not found).
  @visibleForTesting
  int focusItem(bool Function(GameConfigItem item) predicate) {
    final categories = _categories(state.mode);
    for (var c = 0; c < categories.length; c++) {
      final items = _itemsFor(state.mode, categories[c]);
      final row = items.indexWhere(predicate);
      if (row >= 0) {
        state = state.copyWith(
          categoryIndex: c,
          rowIndex: row,
          area: GameConfigArea.content,
        );
        return row;
      }
    }
    return -1;
  }
}
