// Navigation state for the unified Game Configuration page (Global & Per-game).

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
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
    this.rowIndex = 0,
    this.returnToSettings = false,
  });

  final GameConfigMode mode;
  final int rowIndex;

  /// True when opened from System Settings (B returns to Settings); false when
  /// opened from a game tile's Options menu (B returns to Home with the game
  /// tile focused).
  final bool returnToSettings;

  GameConfigNavState copyWith({
    GameConfigMode? mode,
    int? rowIndex,
    bool? returnToSettings,
  }) => GameConfigNavState(
    mode: mode ?? this.mode,
    rowIndex: rowIndex ?? this.rowIndex,
    returnToSettings: returnToSettings ?? this.returnToSettings,
  );

  @override
  bool operator ==(Object other) =>
      other is GameConfigNavState &&
      other.mode == mode &&
      other.rowIndex == rowIndex &&
      other.returnToSettings == returnToSettings;

  @override
  int get hashCode => Object.hash(mode, rowIndex, returnToSettings);
}

final gameConfigNavProvider =
    NotifierProvider<GameConfigNavNotifier, GameConfigNavState>(
      GameConfigNavNotifier.new,
    );

/// Dynamic ordered items shown in the current mode, filtered by detected
/// enhancement systems and the selected game's source kind.
final gameConfigItemsProvider = Provider<List<GameConfigItem>>((ref) {
  final mode = ref.watch(gameConfigNavProvider.select((n) => n.mode));
  final missing = ref.watch(missingEnhancementsProvider);
  final includeControllerProfile = ref
      .watch(controllerProfilePortProvider)
      .isSupported;
  return buildGameConfigItems(
    includeResetAll: !mode.isGlobal,
    missing: missing,
    gameSource: mode.game?.source.kind,
    includeControllerProfile: includeControllerProfile,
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
      final items = buildGameConfigItems(
        includeResetAll: true,
        missing: missing,
        gameSource: game.source.kind,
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

  List<GameConfigItem> get _items => buildGameConfigItems(
    includeResetAll: !state.mode.isGlobal,
    missing: ref.read(missingEnhancementsProvider),
    gameSource: state.mode.game?.source.kind,
  );

  void openGlobal({bool returnToSettings = true}) {
    state = GameConfigNavState(returnToSettings: returnToSettings);
  }

  void openForGame(CatalogApplication game) {
    state = GameConfigNavState(mode: PerGameConfig(game));
  }

  bool up() {
    if (state.rowIndex <= 0) return false;
    final maxIndex = _items.length - 1;
    state = state.copyWith(rowIndex: (state.rowIndex - 1).clamp(0, maxIndex));
    return true;
  }

  bool down() {
    final maxIndex = _items.length - 1;
    if (state.rowIndex >= maxIndex) return false;
    state = state.copyWith(rowIndex: state.rowIndex + 1);
    return true;
  }

  bool pageUp([int step = 5]) {
    if (state.rowIndex <= 0) return false;
    state = state.copyWith(rowIndex: (state.rowIndex - step).clamp(0, 9999));
    return true;
  }

  bool pageDown([int step = 5]) {
    final maxIndex = _items.length - 1;
    if (state.rowIndex >= maxIndex) return false;
    state = state.copyWith(
      rowIndex: (state.rowIndex + step).clamp(0, maxIndex),
    );
    return true;
  }

  bool selectRow(int index) {
    final maxIndex = _items.length - 1;
    if (index < 0 || index > maxIndex || index == state.rowIndex) return false;
    state = state.copyWith(rowIndex: index);
    return true;
  }
}
