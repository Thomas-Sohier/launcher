// The game configuration: global profile and per-game overrides. One view, on
// the full screen or inside Settings; the cursor, the rows and their values
// come from the same providers in both.

import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_hints.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_machine.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_touch.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_rows.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_scope_bar.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_sections.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Inside Settings: [heading], scope strip, tabs and rows scroll together.
class GameConfigEmbeddedView extends StatelessWidget {
  const GameConfigEmbeddedView({
    super.key,
    required this.heading,
    required this.active,
  });

  final Widget heading;

  /// The Settings cursor is on the page, not in the sidebar.
  final bool active;

  @override
  Widget build(BuildContext context) => _GameConfigBody(
    active: active,
    header: [
      heading,
      GameConfigScopeBar(active: active, expandable: true),
      SizedBox(height: context.style.gameConfig.blockGap),
      GameConfigTabs(active: active),
    ],
  );
}

/// On its own: bars and categories as in Settings.
class GameConfigPage extends StatelessWidget {
  const GameConfigPage({super.key, this.fixedStatus});

  /// Readings of the top bar frozen for previews; null follows the machine.
  final SettingsBarStatus? fixedStatus;

  @override
  Widget build(BuildContext context) => LauncherStyleScope.settings(
    child: Builder(
      builder: (context) {
        final style = context.style;
        return ColoredBox(
          color: style.colors.background,
          child: SafeArea(
            child: Column(
              children: [
                _GameConfigTopBar(fixedStatus: fixedStatus),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: style.settings.sidebarWidth,
                        child: const _Sidebar(),
                      ),
                      Container(
                        width: style.settings.hairline,
                        color: style.colors.divider,
                      ),
                      Expanded(
                        child: ColoredBox(
                          color: style.settings.detailPane,
                          child: const _GameConfigBody(
                            active: true,
                            header: [
                              GameConfigScopeBar(
                                active: true,
                                expandable: false,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const _GameConfigFooter(),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _GameConfigTopBar extends ConsumerWidget {
  const _GameConfigTopBar({required this.fixedStatus});

  final SettingsBarStatus? fixedStatus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final game = ref.watch(gameConfigNavProvider.select((n) => n.mode.game));
    return SettingsTopBar(
      icon: LucideIcons.slidersHorizontal,
      title: game == null
          ? strings.text('Game configuration (Global)')
          : '${strings.text('Profile')} · ${game.title}',
      fixedStatus: fixedStatus,
    );
  }
}

class _GameConfigFooter extends ConsumerWidget {
  const _GameConfigFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      SettingsFooterBar(hints: ref.watch(gameConfigHintsProvider));
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style;
    final strings = context.launcher.strings;
    final categories = ref.watch(gameConfigCategoriesProvider);
    final open = ref.watch(gameConfigActiveCategoryProvider);
    final onCategories = ref.watch(
      gameConfigNavProvider.select((n) => n.area == GameConfigArea.categories),
    );
    final game = ref.watch(gameConfigNavProvider.select((n) => n.mode.game));
    final isGlobal = game == null;
    final count = game == null
        ? 0
        : ref.watch(
            gameConfigOverridesProvider(game.id).select((e) => e.length),
          );
    return ColoredBox(
      color: style.colors.chrome,
      child: SingleChildScrollView(
        padding: style.settings.sidebarPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SidebarSectionHeading(
              label: strings.text(isGlobal ? 'Global profile' : 'Game profile'),
              first: true,
            ),
            for (final (index, category) in categories.indexed) ...[
              SizedBox(height: style.gameConfig.sidebarGap),
              Touchable(
                target: gameConfigTarget(TouchCategory(index)),
                child: SidebarItem(
                  title: strings.text(category.label),
                  icon: category.icon,
                  isCurrent: category == open,
                  dimmed: !onCategories,
                  count: category == GameConfigCategory.summary && count > 0
                      ? '$count'
                      : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// [header] and the rows in one scroll view that keeps the cursor in view.
class _GameConfigBody extends ConsumerStatefulWidget {
  const _GameConfigBody({required this.active, required this.header});

  final bool active;
  final List<Widget> header;

  @override
  ConsumerState<_GameConfigBody> createState() => _GameConfigBodyState();
}

class _GameConfigBodyState extends ConsumerState<_GameConfigBody> {
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _reveal(jump: true);
    // The machine is read here, not in the quick menu: what cannot be applied
    // is dimmed and the values are the ones in force.
    final readings = ref.read(machineReadingsProvider.notifier);
    unawaited(Future.microtask(() => readings.read(gameConfigReadings)));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pruneKeys(List<GameConfigItem> items) {
    final ids = {for (final item in items) item.id};
    _keys.removeWhere((id, _) => !ids.contains(id));
  }

  /// Scrolls just enough to show the focused row, with what introduces it.
  void _reveal({bool jump = false}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final position = _scroll.position;
        final nav = ref.read(gameConfigNavProvider);
        final id = ref.read(gameConfigFocusedItemProvider)?.id;
        final box = id == null
            ? null
            : _keys[id]?.currentContext?.findRenderObject();
        var offset = position.pixels;
        if (!nav.onContent || nav.rowIndex == 0 || box == null) {
          offset = 0;
        } else {
          final viewport = RenderAbstractViewport.of(box);
          final margin = context.style.gameConfig.scrollMargin;
          final top = viewport.getOffsetToReveal(box, 0).offset - margin;
          final bottom = viewport.getOffsetToReveal(box, 1).offset + margin;
          if (offset > top) offset = top;
          if (offset < bottom) offset = bottom;
        }
        offset = offset.clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        );
        if (jump) {
          _scroll.jumpTo(offset);
        } else {
          _scroll.scrollTo(offset, motion: context.motion);
        }
      });

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(
        gameConfigNavProvider.select((n) => (n.mode, n.categoryIndex)),
        (_, _) => _reveal(jump: true),
      )
      ..listen(
        gameConfigNavProvider.select((n) => (n.area, n.rowIndex)),
        (_, _) => _reveal(),
      )
      ..listen(
        gameConfigCategoryItemsProvider,
        (_, items) => _pruneKeys(items),
      );
    final settings = context.style.settings;
    return SingleChildScrollView(
      controller: _scroll,
      padding: settings.contentPadding,
      child: SettingsColumn(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...widget.header,
            SizedBox(height: context.style.gameConfig.blockGap),
            GameConfigSections(
              active: widget.active,
              keyOf: (id) => _keys.putIfAbsent(id, GlobalKey.new),
            ),
          ],
        ),
      ),
    );
  }
}
