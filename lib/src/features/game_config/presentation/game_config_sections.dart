// The rows of the open category under their headings, with what only some
// categories add: the graphics pipeline and its conflicts, the summary table.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/graphics_status.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_touch.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_rows.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class GameConfigSections extends ConsumerWidget {
  const GameConfigSections({
    super.key,
    required this.active,
    required this.keyOf,
  });

  /// The cursor may be on a row.
  final bool active;

  /// Key of the row [id], for the page to keep it in view.
  final Key Function(String id) keyOf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style.gameConfig;
    final strings = context.launcher.strings;
    final category = ref.watch(gameConfigActiveCategoryProvider);
    final items = ref.watch(gameConfigCategoryItemsProvider);
    final focused = active
        ? ref.watch(gameConfigFocusedItemProvider.select((item) => item?.id))
        : null;
    if (category == GameConfigCategory.summary) {
      return _Summary(items: items, focusedId: focused, keyOf: keyOf);
    }
    final children = <Widget>[
      if (category == GameConfigCategory.graphics) const _GraphicsHeader(),
    ];
    for (final (index, item) in items.indexed) {
      if (item.section case final section?) {
        if (index > 0) children.add(const GameConfigDivider());
        children.add(ConsoleSectionLabel(strings.text(section)));
      }
      children
        ..add(SizedBox(height: style.rowGap))
        ..add(
          GameConfigRowView(
            key: keyOf(item.id),
            item: item,
            focused: item.id == focused,
          ),
        );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

/// Rule between two sections, with the gap of a block on both sides.
class GameConfigDivider extends StatelessWidget {
  const GameConfigDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: context.style.gameConfig.blockGap),
    child: ColoredBox(
      color: context.style.colors.divider,
      child: SizedBox(
        width: double.infinity,
        height: context.style.surfaces.rule,
      ),
    ),
  );
}

typedef _Pipeline = ({
  String optiscaler,
  bool optiscalerOn,
  String mako,
  bool makoOn,
  ValueList<String> warnings,
});

class _GraphicsHeader extends ConsumerWidget {
  const _GraphicsHeader();

  static _Pipeline _of(GameConfigValues values, AppStrings strings) {
    final chosen = values.enhancements;
    bool active(Enhancement engine) =>
        graphicsEngineActive(engine, chosen, values.missing);
    final upscaler = chosen[optiscalerUpscaler];
    final ratio = chosen[optiscalerQuality];
    final optiscalerOn = active(optiscaler);
    final makoOn = active(mako);
    return (
      optiscaler: optiscalerOn
          ? 'OptiScaler · ${[formatGameConfigOption(optiscalerUpscaler, upscaler, strings), if (ratio != optiscalerQuality.initial) formatGameConfigOption(optiscalerQuality, ratio, strings)].join(' ')}'
          : 'OptiScaler · ${strings.text('Auto')}',
      optiscalerOn: optiscalerOn,
      mako: makoOn
          ? 'MAKO · ${formatGameConfigOption(makoOutput, chosen[makoOutput], strings)}'
          : 'MAKO · ${strings.switchState(on: false)}',
      makoOn: makoOn,
      warnings: ValueList(values.warnings),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style.gameConfig;
    final strings = context.launcher.strings;
    final pipeline = ref.watch(
      gameConfigValuesProvider.select((values) => _of(values, strings)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: style.cardPadding,
          decoration: style.pipeline,
          child: Row(
            children: [
              Icon(
                LucideIcons.sparkles,
                size: style.tabIconSize,
                color: context.style.colors.accent,
              ),
              SizedBox(width: style.pipelineGap),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        pipeline.optiscaler,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.pipelineStep(
                          active: pipeline.optiscalerOn,
                        ),
                      ),
                    ),
                    SizedBox(width: style.pipelineGap),
                    Icon(
                      LucideIcons.arrowRight,
                      size: style.metaIconSize,
                      color: context.style.colors.textSubtle,
                    ),
                    SizedBox(width: style.pipelineGap),
                    Text(
                      pipeline.mako,
                      style: style.pipelineStep(active: pipeline.makoOn),
                    ),
                  ],
                ),
              ),
              SizedBox(width: style.pipelineGap),
              Text(strings.text('Active pipeline'), style: style.metaInherited),
            ],
          ),
        ),
        for (final warning in pipeline.warnings) ...[
          SizedBox(height: style.rowGap),
          Container(
            padding: style.cardPadding,
            decoration: context.style.surfaces.quickWarningCard,
            child: Text(
              strings.text(warning),
              style: context.style.text.consoleRowDescription,
            ),
          ),
        ],
        SizedBox(height: style.blockGap),
      ],
    );
  }
}

class _Summary extends ConsumerWidget {
  const _Summary({
    required this.items,
    required this.focusedId,
    required this.keyOf,
  });

  final List<GameConfigItem> items;
  final String? focusedId;
  final Key Function(String id) keyOf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style.gameConfig;
    final strings = context.launcher.strings;
    final game = ref.watch(
      gameConfigNavProvider.select((n) => n.mode.game?.title ?? ''),
    );
    final overrides = items.whereType<GameConfigOverrideItem>().toList();
    const resetAll = GameConfigResetAllItem();
    final reset = ref.watch(
      gameConfigValuesProvider.select((values) => values.rowOf(resetAll)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: ConsoleSectionLabel(strings.overridesOf(game))),
            Text(strings.gameChanges(overrides.length), style: style.figure),
          ],
        ),
        SizedBox(height: style.rowGap),
        DecoratedBox(
          decoration: style.card,
          child: ClipRRect(
            borderRadius: style.tableRadius,
            child: overrides.isEmpty
                ? Padding(
                    padding: style.cardPadding,
                    child: Text(
                      strings.text(
                        'No active override — this game follows the global profile entirely.',
                      ),
                      style: context.style.text.consoleMessage,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, item) in overrides.indexed)
                        _OverrideRow(
                          key: keyOf(item.id),
                          item: item,
                          focused: item.id == focusedId,
                          last: index == overrides.length - 1,
                        ),
                    ],
                  ),
          ),
        ),
        const GameConfigDivider(),
        ConsoleSectionLabel(strings.text(resetAll.section!)),
        SizedBox(height: style.rowGap),
        FocusFrame(
          key: keyOf(resetAll.id),
          active: focusedId == resetAll.id,
          outline: false,
          child: Touchable(
            target: gameConfigTarget(TouchRow(resetAll.id)),
            child: ConsoleCard(
              danger: true,
              focused: focusedId == resetAll.id,
              dimmed: !reset.enabled,
              child: Row(
                children: [
                  Icon(
                    LucideIcons.rotateCcw,
                    size: context.style.surfaces.consoleIconSize,
                    color: context.style.colors.danger,
                  ),
                  SizedBox(width: context.style.surfaces.consoleIconGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.text(resetAll.label),
                          style: context.style.text.consoleRowLabel.copyWith(
                            color: context.style.colors.dangerText,
                          ),
                        ),
                        Text(
                          reset.disabledReason ??
                              strings.clearsOverridesOf(game),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.style.text.consoleRowDescription,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _OverrideRow extends StatelessWidget {
  const _OverrideRow({
    super.key,
    required this.item,
    required this.focused,
    required this.last,
  });

  final GameConfigOverrideItem item;
  final bool focused;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final style = context.style.gameConfig;
    final entry = item.entry;
    return Container(
      height: style.tableRowHeight,
      padding: style.tableRowPadding,
      decoration: style.tableRow(focused: focused, last: last),
      child: Row(
        children: [
          Expanded(
            child: Text(
              entry.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.tableLabel,
            ),
          ),
          Text(entry.globalText, style: style.tableGlobal),
          SizedBox(width: style.tableGap),
          Icon(
            LucideIcons.arrowRight,
            size: style.metaIconSize,
            color: context.style.colors.textSubtle,
          ),
          SizedBox(width: style.tableGap),
          Text(entry.valueText, style: style.tableValue),
          SizedBox(width: style.tableButtonGap),
          Touchable(
            target: gameConfigTarget(TouchReset(item.id)),
            child: Container(
              padding: style.tableButtonPadding,
              decoration: style.button(),
              child: Text(
                context.launcher.strings.text('Restore'),
                style: style.tableButtonLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
