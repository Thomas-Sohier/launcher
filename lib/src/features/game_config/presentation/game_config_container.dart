import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/presentation/game_config_view.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

class GameConfigContainer extends ConsumerWidget {
  const GameConfigContainer({super.key});

  static GameConfigTab _tabForCategory(GameConfigCategory category) =>
      switch (category) {
        GameConfigCategory.performance => GameConfigTab.performance,
        GameConfigCategory.graphics => GameConfigTab.graphics,
        GameConfigCategory.controller => GameConfigTab.controller,
        GameConfigCategory.summary => GameConfigTab.summary,
      };

  static GameConfigCategory _categoryForTab(GameConfigTab tab) => switch (tab) {
    GameConfigTab.performance => GameConfigCategory.performance,
    GameConfigTab.graphics => GameConfigCategory.graphics,
    GameConfigTab.controller => GameConfigCategory.controller,
    GameConfigTab.summary => GameConfigCategory.summary,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(gameConfigNavProvider);
    final categories = ref.watch(gameConfigCategoriesProvider);
    final activeCategory = ref.watch(gameConfigActiveCategoryProvider);
    final items = ref.watch(gameConfigCategoryItemsProvider);
    final missing = ref.watch(missingEnhancementsProvider);
    final entries = ref.watch(
      configProvider.select((c) => c.value?.allEntries ?? const <MenuEntry>[]),
    );
    final game = nav.mode.game;

    final gamesById = <String, GameConfigScopeEntry>{
      if (game != null)
        game.id: GameConfigScopeEntry(id: game.id, label: game.title),
      for (final app in entries)
        app.id: GameConfigScopeEntry(id: app.id, label: app.title),
    };

    final selectedItem = nav.onContent
        ? items.elementAtOrNull(nav.rowIndex)
        : null;
    final selectedHelp = selectedItem == null
        ? null
        : switch (selectedItem) {
            GameConfigPerfItem(:final field) => perfFieldHelp(field),
            GameConfigEnhancementItem(:final option) => enhancementOptionHelp(
              option,
              missing,
            ),
            GameConfigEnhancementStatusItem(:final system) =>
              enhancementSystemHelp(system, missing),
            GameConfigControllerTargetItem() ||
            GameConfigGyroModeItem() ||
            GameConfigGyroActivationItem() ||
            GameConfigGyroSensitivityItem() ||
            GameConfigGyroInvertYItem() ||
            GameConfigPaddleItem() ||
            GameConfigResetAllItem() => null,
          };

    final canTogglePin =
        game == null &&
        selectedItem is GameConfigEnhancementItem &&
        !selectedItem.option.isMissing(missing);

    return LauncherRouteScaffold(
      body: LauncherStyleScope.settings(
        child: GameConfigView(
          embedded: false,
          initialScopeId: game?.id ?? kGlobalGameScopeId,
          initialTab: _tabForCategory(activeCategory),
          games: gamesById.values.toList(growable: false),
          onBack: () =>
              ref.read(shellControllerProvider.notifier).leaveGameConfig(),
          onScopeChanged: (id) {
            final notifier = ref.read(gameConfigNavProvider.notifier);
            if (id == kGlobalGameScopeId) {
              notifier.openGlobal();
              return;
            }
            final target = entries.where((e) => e.id == id).firstOrNull;
            if (target != null) {
              notifier.openForGame(target.toCatalogApplication());
            }
          },
          onTabChanged: (tab) {
            final idx = categories.indexOf(_categoryForTab(tab));
            if (idx >= 0) {
              ref.read(gameConfigNavProvider.notifier).selectCategory(idx);
            }
          },
          onHelp: selectedHelp == null
              ? null
              : () => ref.read(modalProvider.notifier).show(selectedHelp),
          onToggleQuickPin: !canTogglePin
              ? null
              : () => unawaited(
                  ref
                      .read(settingsActionsProvider)
                      .toggleQuickPin(selectedItem.option),
                ),
        ),
      ),
    );
  }
}
