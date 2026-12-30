// Controller/keyboard and touch handler of the Game Configuration page, full
// screen or inside Settings: the only place that moves its cursor and asks
// `GameConfigActions` for a change. ←/→ adjusts at once, as in the quick menu.

import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_actions.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_touch.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';

/// Where the page is when it is part of Settings.
class GameConfigHost {
  const GameConfigHost({required this.onBack, this.onSidebar});

  /// B: back to what the page was opened from.
  final void Function() onBack;

  /// Left of the first tab; null where there is nothing on the left.
  final void Function()? onSidebar;
}

class GameConfigInput extends ShellInput {
  GameConfigInput(super.ref, this._routes);

  final ShellRoutes _routes;

  GameConfigNavNotifier get _nav => ref.read(gameConfigNavProvider.notifier);
  GameConfigActions get _actions => ref.read(gameConfigActionsProvider);
  GameConfigItem? get _item => ref.read(gameConfigFocusedItemProvider);
  GameConfigRow _rowOf(GameConfigItem item) =>
      ref.read(gameConfigValuesProvider).rowOf(item);

  /// [host] is null on the full-screen page.
  void handle(NavKey key, {GameConfigHost? host}) {
    final nav = ref.read(gameConfigNavProvider);
    switch (key) {
      case NavKey.up:
        cursor(moved: _up(nav.area, embedded: host != null));
      case NavKey.down:
        cursor(moved: _down(nav.area, embedded: host != null));
      case NavKey.left:
        _sideways(nav.area, -1, host);
      case NavKey.right:
        _sideways(nav.area, 1, host);
      case NavKey.l2:
        cursor(moved: _nav.pageUp());
      case NavKey.r2:
        cursor(moved: _nav.pageDown());
      case NavKey.l:
        cursor(moved: _nav.previousCategory());
      case NavKey.r:
        cursor(moved: _nav.nextCategory());
      case NavKey.a:
        switch (nav.area) {
          case GameConfigArea.content:
            _activate(_item);
          case GameConfigArea.fullScreen:
            _expand();
          case GameConfigArea.scope || GameConfigArea.categories:
            cursor(moved: _nav.enterContent());
        }
      case NavKey.y when nav.onContent:
        if (nav.mode.isGlobal) {
          _togglePin(_item);
        } else {
          _reset(_item);
        }
      case NavKey.x:
        _resetAll();
      case (NavKey.plus || NavKey.minus) when nav.onContent:
        _showHelp(_item);
      case NavKey.b:
        sfx(SoundEffect.back);
        if (host != null) {
          host.onBack();
        } else if (nav.area == GameConfigArea.categories) {
          _routes.leaveGameConfig();
        } else {
          _nav.focusArea(GameConfigArea.categories);
        }
      default:
        sfx(SoundEffect.boundary);
    }
  }

  /// From the bottom up: rows, tabs, scope strip. The full-screen page has its
  /// categories on the side instead of tabs.
  bool _up(GameConfigArea area, {required bool embedded}) => switch (area) {
    GameConfigArea.content =>
      _nav.up() ||
          _nav.focusArea(
            embedded ? GameConfigArea.categories : GameConfigArea.scope,
          ),
    GameConfigArea.categories =>
      !embedded && _nav.up() || _nav.focusArea(GameConfigArea.scope),
    GameConfigArea.scope || GameConfigArea.fullScreen => false,
  };

  bool _down(GameConfigArea area, {required bool embedded}) => switch (area) {
    GameConfigArea.content => _nav.down(),
    GameConfigArea.categories => embedded ? _nav.enterContent() : _nav.down(),
    GameConfigArea.scope || GameConfigArea.fullScreen =>
      embedded ? _nav.focusArea(GameConfigArea.categories) : _nav.leaveScope(),
  };

  void _sideways(GameConfigArea area, int delta, GameConfigHost? host) {
    switch (area) {
      case GameConfigArea.content:
        _step(_item, delta);
      case GameConfigArea.categories:
        if (host == null) {
          return cursor(moved: delta > 0 && _nav.enterContent());
        }
        if (delta > 0) return cursor(moved: _nav.nextCategory());
        if (_nav.previousCategory()) return cursor(moved: true);
        _toSidebar(host);
      case GameConfigArea.scope:
        final scopes = [null, ...ref.read(gameConfigScopesProvider)];
        final open = ref.read(gameConfigNavProvider).mode.game?.id;
        final next = scopes.indexWhere((game) => game?.id == open) + delta;
        if (next < 0) {
          // The full-screen page has its own column there.
          if (host != null) return _toSidebar(host);
          return cursor(moved: _nav.focusArea(GameConfigArea.categories));
        }
        if (next < scopes.length) {
          return cursor(moved: _nav.selectScope(scopes[next]));
        }
        cursor(
          moved: host != null && _nav.focusArea(GameConfigArea.fullScreen),
        );
      case GameConfigArea.fullScreen:
        cursor(moved: delta < 0 && _nav.focusArea(GameConfigArea.scope));
    }
  }

  void _toSidebar(GameConfigHost host) {
    final leave = host.onSidebar;
    cursor(moved: leave != null);
    leave?.call();
  }

  void _expand() {
    sfx(SoundEffect.select);
    _routes.expandGameConfig();
  }

  /// A finger acts on what it touches, wherever the cursor was.
  void touch(GameConfigTouch target) {
    switch (target) {
      case TouchScope(:final game):
        final moved = _nav.focusArea(GameConfigArea.scope);
        if (_nav.selectScope(game) || moved) sfx(SoundEffect.move);
      case TouchFullScreen():
        _expand();
      case TouchCategory(:final index):
        if (_nav.selectCategory(index)) sfx(SoundEffect.move);
      case TouchRowPart(:final id):
        final items = ref.read(gameConfigCategoryItemsProvider);
        final index = items.indexWhere((item) => item.id == id);
        if (index < 0) return;
        final moved = _nav.selectRow(index);
        _touchRow(items[index], target, moved: moved);
    }
  }

  void _touchRow(
    GameConfigItem item,
    TouchRowPart target, {
    required bool moved,
  }) {
    switch (target) {
      case TouchRow():
        // A first tap selects a row, the next one is A; a switch flips at once.
        if (moved && !_isToggle(item)) return sfx(SoundEffect.move);
        _activate(item);
      case TouchStep(:final delta):
        _step(item, delta);
      case TouchValue(:final value):
        final row = _rowOf(item);
        if (!row.enabled) return sfx(SoundEffect.boundary);
        if (row.value == value) return;
        _set(item, value);
      case TouchReset():
        _reset(item);
      case TouchPin():
        _togglePin(item);
    }
  }

  bool _isToggle(GameConfigItem item) =>
      item is GameConfigHdrItem ||
      item is GameConfigOverrideItem ||
      item.isToggle;

  void _set(GameConfigItem item, Object? value) {
    sfx(SoundEffect.move);
    run(_actions.setValue(item, value));
  }

  void _step(GameConfigItem? item, int delta, {bool wrap = false}) {
    if (item == null) return sfx(SoundEffect.boundary);
    final values = ref.read(gameConfigValuesProvider);
    final row = values.rowOf(item);
    if (!row.enabled || row.choices.length < 2) {
      return sfx(SoundEffect.boundary);
    }
    if (item is GameConfigPerfItem &&
        delta > 0 &&
        (row.value == null ||
            (item.field == PerfField.cpuMaxFreqMhz && row.value == 0))) {
      final initial = initialChoiceFromAuto(
        item.field,
        choices: row.choices,
        currentSplWatts:
            values.effectivePerf.tdpWatts ?? values.machine.quick.tdp?.current,
      );
      if (initial != null) return _set(item, initial);
    }
    // Nothing chosen and no place for it: the first step gives the first
    // choice, whichever way it goes.
    final index = row.choices.indexOf(row.value);
    var next = index < 0 ? 0 : index + delta;
    if (wrap) next %= row.choices.length;
    if (next < 0 || next >= row.choices.length) {
      return sfx(SoundEffect.boundary);
    }
    _set(item, row.choices[next]);
  }

  void _activate(GameConfigItem? item) {
    if (item == null) return sfx(SoundEffect.boundary);
    final missing = ref.read(missingEnhancementsProvider);
    final row = _rowOf(item);
    switch (item) {
      case GameConfigEnhancementStatusItem():
        _showHelp(item);
      case GameConfigEnhancementItem(:final option)
          when option.isMissing(missing):
        _showHelp(item);
      case _ when !row.enabled:
        sfx(SoundEffect.boundary);
      case GameConfigResetAllItem():
        _resetAll();
      case GameConfigOverrideItem():
        _reset(item);
      case GameConfigHdrItem():
        sfx(SoundEffect.select);
        run(_actions.setValue(item, null));
      case _ when item.isToggle:
        sfx(SoundEffect.select);
        run(
          _actions.setValue(
            item,
            // Same place in the list as the one it is not on.
            row.choices
                .where((c) => c != null)
                .elementAt(
                  row.choices.where((c) => c != null).first == row.value
                      ? 1
                      : 0,
                ),
          ),
        );
      case _ when item.isSlider:
        _showHelp(item);
      default:
        _step(item, 1, wrap: true);
    }
  }

  void _togglePin(GameConfigItem? item) {
    if (item is! GameConfigEnhancementItem || !_rowOf(item).pinnable) {
      return sfx(SoundEffect.boundary);
    }
    sfx(SoundEffect.select);
    run(_actions.togglePin(item.option));
  }

  void _reset(GameConfigItem? item) {
    if (item == null || !_rowOf(item).overridden) {
      return sfx(SoundEffect.boundary);
    }
    sfx(SoundEffect.select);
    run(_actions.reset(item));
    say('Reset to global default');
  }

  void _resetAll() {
    if (!ref.read(gameConfigValuesProvider).hasOverrides) {
      return sfx(SoundEffect.boundary);
    }
    sfx(SoundEffect.select);
    run(_actions.resetAll());
    say('Overrides reset to global defaults');
  }

  void _showHelp(GameConfigItem? item) {
    final help = item == null ? null : _helpOf(item);
    if (help == null) return sfx(SoundEffect.boundary);
    sfx(SoundEffect.menuOpen);
    modal.show(help);
  }

  HelpBubbleState? _helpOf(GameConfigItem item) =>
      gameConfigItemHelp(item, ref.read(missingEnhancementsProvider));
}
