// The strip that chooses the profile being edited, and the tabs of the
// embedded page.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_touch.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_rows.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class GameConfigScopeBar extends ConsumerStatefulWidget {
  const GameConfigScopeBar({
    super.key,
    required this.active,
    required this.expandable,
  });

  /// The cursor may be here: false while it is elsewhere in Settings.
  final bool active;

  /// Offers the full-screen page.
  final bool expandable;

  @override
  ConsumerState<GameConfigScopeBar> createState() => _GameConfigScopeBarState();
}

class _GameConfigScopeBarState extends ConsumerState<GameConfigScopeBar> {
  final _selected = GlobalKey();

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  /// There may be more games than room.
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final target = _selected.currentContext;
    if (!mounted || target == null) return;
    final box = target.findRenderObject();
    if (box == null) return;
    unawaited(
      Scrollable.of(target).position.ensureVisible(
        box,
        alignment: .5,
        duration: context.motion.medium,
        curve: context.motion.standard,
      ),
    );
  });

  @override
  Widget build(BuildContext context) {
    ref.listen(
      gameConfigNavProvider.select((n) => n.mode),
      (_, _) => _reveal(),
    );
    final style = context.style.gameConfig;
    final strings = context.launcher.strings;
    final (open, area) = ref.watch(
      gameConfigNavProvider.select((n) => (n.mode.game, n.area)),
    );
    final games = ref.watch(gameConfigScopesProvider);
    final onScope = widget.active && area == GameConfigArea.scope;
    Widget pill(CatalogApplication? game) {
      final selected = game?.id == open?.id;
      return _ScopePill(
        key: selected ? _selected : ValueKey(game?.id),
        label: game?.title ?? strings.text('Global (default)'),
        selected: selected,
        focused: selected && onScope,
        target: TouchScope(game),
      );
    }

    return Container(
      height: style.stripHeight,
      padding: style.cardPadding,
      decoration: style.card,
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  pill(null),
                  if (games.isNotEmpty) ...[
                    SizedBox(width: style.pillGap),
                    Padding(
                      padding: style.scopeRuleMargin,
                      child: ColoredBox(
                        color: context.style.colors.borderHairline,
                        child: SizedBox(
                          width: context.style.surfaces.rule,
                          height: style.scopeRuleHeight,
                        ),
                      ),
                    ),
                  ],
                  for (final game in games) ...[
                    SizedBox(width: style.pillGap),
                    pill(game),
                  ],
                ],
              ),
            ),
          ),
          SizedBox(width: style.stripGap),
          Text(
            open == null
                ? strings.text('Applied to all games')
                : strings.gameOverrides(
                    ref.watch(
                      gameConfigOverridesProvider(
                        open.id,
                      ).select((entries) => entries.length),
                    ),
                  ),
            style: style.figure,
          ),
          if (widget.expandable) ...[
            SizedBox(width: style.stripGap),
            FocusFrame(
              active: widget.active && area == GameConfigArea.fullScreen,
              outline: false,
              child: Touchable(
                target: gameConfigTarget(const TouchFullScreen()),
                child: Container(
                  height: style.pillHeight,
                  padding: style.pillPadding,
                  decoration: style.button(
                    focused: widget.active && area == GameConfigArea.fullScreen,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      strings.text('Full-screen view'),
                      style: style.buttonLabel,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScopePill extends StatelessWidget {
  const _ScopePill({
    super.key,
    required this.label,
    required this.selected,
    required this.focused,
    required this.target,
  });

  final String label;
  final bool selected;
  final bool focused;
  final GameConfigTouch target;

  @override
  Widget build(BuildContext context) {
    final style = context.style.gameConfig;
    return FocusFrame(
      active: focused,
      outline: false,
      child: Touchable(
        target: gameConfigTarget(target),
        child: AnimatedContainer(
          duration: context.motion.fast,
          curve: context.motion.standard,
          height: style.pillHeight,
          padding: style.pillPadding,
          decoration: style.pill(selected: selected, focused: focused),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              maxLines: 1,
              style: style.pillLabel(selected: selected),
            ),
          ),
        ),
      ),
    );
  }
}

/// The categories, side by side above the rows.
class GameConfigTabs extends ConsumerWidget {
  const GameConfigTabs({super.key, required this.active});

  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style.gameConfig;
    final surfaces = context.style.surfaces;
    final categories = ref.watch(gameConfigCategoriesProvider);
    final open = ref.watch(gameConfigActiveCategoryProvider);
    final onTabs = ref.watch(
      gameConfigNavProvider.select((n) => n.area == GameConfigArea.categories),
    );
    return Container(
      padding: surfaces.consoleTrackPadding,
      decoration: style.tabTrack,
      child: Row(
        children: [
          for (final (index, category) in categories.indexed) ...[
            if (index > 0) SizedBox(width: surfaces.consoleSmallGap),
            Expanded(
              child: _GameConfigTab(
                category: category,
                selected: category == open,
                focused: active && onTabs && category == open,
                target: TouchCategory(index),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GameConfigTab extends StatelessWidget {
  const _GameConfigTab({
    required this.category,
    required this.selected,
    required this.focused,
    required this.target,
  });

  final GameConfigCategory category;
  final bool selected;
  final bool focused;
  final GameConfigTouch target;

  @override
  Widget build(BuildContext context) {
    final style = context.style.gameConfig;
    final label = style.pillLabel(selected: selected);
    return FocusFrame(
      active: focused,
      outline: false,
      child: Touchable(
        target: gameConfigTarget(target),
        child: AnimatedContainer(
          duration: context.motion.fast,
          curve: context.motion.standard,
          height: style.tabHeight,
          alignment: Alignment.center,
          decoration: style.pill(selected: selected, focused: focused),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  category.icon,
                  size: style.tabIconSize,
                  color: label.color,
                ),
                SizedBox(width: style.tabGap),
                Text(
                  context.launcher.strings.text(category.shortLabel),
                  style: label,
                ),
                if (category == GameConfigCategory.summary) ...[
                  SizedBox(width: style.tabGap),
                  GameConfigCount(
                    builder: (count) => '($count)',
                    style: style.tabCount(selected: selected),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How many overrides the open game has.
class GameConfigCount extends ConsumerWidget {
  const GameConfigCount({
    super.key,
    required this.builder,
    required this.style,
  });

  final String Function(int count) builder;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final game = ref.watch(gameConfigNavProvider.select((n) => n.mode.game));
    if (game == null) return const SizedBox.shrink();
    final count = ref.watch(
      gameConfigOverridesProvider(game.id).select((entries) => entries.length),
    );
    return Text(builder(count), style: style);
  }
}
