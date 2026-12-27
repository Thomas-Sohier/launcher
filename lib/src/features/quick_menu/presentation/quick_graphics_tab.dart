// Graphics tab of the quick menu: the chain in use and its conflicts, then one
// accordion per engine. The lines come from [quickGraphicsLines].

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart'
    as mako_mod;
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart'
    as opti_mod;
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_reveal.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_row.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Concise status summary of one graphics engine (e.g. `×2`, `FSR 3.1 · 1.5×`).
({String label, bool active}) _engineSummary(
  QuickSubMenu sub,
  EnhancementValues values,
  AppStrings strings,
) => switch (sub) {
  QuickSubMenu.mako => () {
    final loaded = values.isOn(mako_mod.makoLoad);
    final output = values[mako_mod.makoOutput];
    if (!loaded || output == 'off') {
      return (label: 'Off', active: false);
    }
    return (
      label: strings.text(mako_mod.makoOutput.choice(output).label),
      active: true,
    );
  }(),
  QuickSubMenu.optiscaler => () {
    final upscaler = values[opti_mod.optiscalerUpscaler];
    final ratio = values[opti_mod.optiscalerQuality];
    String short(EnhancementOption option, String id) =>
        quickChoiceLabel(strings, option, option.choice(id));
    final upLabel = short(opti_mod.optiscalerUpscaler, upscaler);
    final ratioShort = ratio == 'auto'
        ? null
        : short(opti_mod.optiscalerQuality, ratio);
    final active = upscaler != 'auto' || ratio != 'auto';
    return (
      label: ratioShort == null ? upLabel : '$upLabel · $ratioShort',
      active: active,
    );
  }(),
};

String _engineSubtitleKey(QuickSubMenu sub, {required bool makoLive}) =>
    switch (sub) {
      QuickSubMenu.mako =>
        makoLive ? 'Frame generation · Live' : 'Frame generation · On launch',
      QuickSubMenu.optiscaler => 'Upscaling · On launch',
    };

/// The chain in use: `OptiScaler · Auto → MAKO · Off`.
class QuickPipelineBar extends ConsumerWidget {
  const QuickPipelineBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final values = ref.watch(quickEnhancementsProvider);
    final installed = ref.watch(quickSubMenusProvider);
    final style = context.style;
    final colors = style.colors;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final stages = [
      for (final sub in QuickSubMenu.values)
        if (installed.contains(sub))
          _engineSummary(sub, values, strings)
        else
          (label: strings.text('Not installed'), active: false),
    ];
    return Container(
      padding: style.surfaces.consoleCardPadding,
      decoration: style.surfaces.quickRecessedCard,
      child: Row(
        children: [
          Icon(
            LucideIcons.sparkles,
            color: stages.any((s) => s.active)
                ? colors.accent
                : colors.tileStatus,
            size: modal.quickPipelineIconSize,
          ),
          SizedBox(width: style.surfaces.consoleIconGap),
          Expanded(
            child: Wrap(
              spacing: modal.quickPipelineItemGap,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final (index, stage) in stages.indexed) ...[
                  if (index > 0)
                    Icon(
                      LucideIcons.arrowRight,
                      color: colors.textSubtle,
                      size: modal.quickPipelineArrowSize,
                    ),
                  Text(
                    '${QuickSubMenu.values[index].title} · ${stage.label}',
                    style: style.text.quickReading.copyWith(
                      color: stage.active ? colors.accent : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One graphics engine: its header, then [lines] when it is open.
class QuickEngine extends ConsumerWidget {
  const QuickEngine({
    super.key,
    required this.subMenu,
    required this.lines,
    required this.expertsOpen,
    required this.layout,
    this.first = false,
  });

  final QuickSubMenu subMenu;
  final List<QuickItem> lines;
  final bool expertsOpen;
  final Object layout;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toggle = QuickSectionToggle.forSubMenu(subMenu);
    final focused = ref.watch(
      quickMenuProvider.select((current) => current == toggle),
    );
    final installed = ref.watch(
      quickSubMenusProvider.select((all) => all.contains(subMenu)),
    );
    final appId = ref.watch(perfMenuProvider.select((p) => p.appId));
    final live =
        appId == null ||
        ref.read(enhancementSessionProvider).isLoaded(mako_mod.mako, appId);
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final open = lines.isNotEmpty;
    final summary = installed
        ? _engineSummary(subMenu, ref.watch(quickEnhancementsProvider), strings)
        : (label: strings.text('Not installed'), active: false);
    final content = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                subMenu.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleRowLabelStrong,
              ),
              Text(
                strings.text(_engineSubtitleKey(subMenu, makoLive: live)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleRowDescription,
              ),
            ],
          ),
        ),
        SizedBox(width: surfaces.consoleInlineGap),
        Text(
          summary.label,
          style: style.text.consoleValueSmall.copyWith(
            color: summary.active ? null : style.colors.muted,
          ),
        ),
        if (installed) ...[
          SizedBox(width: surfaces.consoleInlineGap),
          QuickFoldChevron(open: open),
        ],
      ],
    );
    final header = QuickReveal(
      active: focused,
      first: first,
      layout: (toggle, layout),
      child: Touchable(
        target: TouchItem(TouchArea.choice, toggle),
        child: open
            ? Container(
                padding: surfaces.consoleCardPadding,
                decoration: surfaces.quickAccordionHeader(focused: focused),
                child: content,
              )
            : ConsoleCard(
                focused: focused,
                active: summary.active,
                dimmed: !installed,
                child: content,
              ),
      ),
    );
    if (!open) return header;
    return DecoratedBox(
      decoration: surfaces.consoleCard(focused: false),
      child: ClipRRect(
        borderRadius: style.radii.borderMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Container(
              padding: style.modal.quickAccordionBodyPadding,
              decoration: surfaces.quickAccordionBody,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, item) in lines.indexed) ...[
                    if (index > 0) SizedBox(height: surfaces.consoleRowGap),
                    QuickRowItem(
                      row: item,
                      open: expertsOpen,
                      layout: layout,
                      hideNextLaunchNote: true,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Combinations that work against each other.
class QuickGraphicsWarnings extends ConsumerWidget {
  const QuickGraphicsWarnings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final warnings = _graphicsWarnings(ref, ref.watch(quickSubMenusProvider));
    return Column(
      children: [
        for (final warning in warnings)
          Padding(
            padding: EdgeInsets.only(top: surfaces.consoleRowGap),
            child: ConsoleCard(
              danger: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    LucideIcons.triangleAlert,
                    color: style.colors.danger,
                    size: surfaces.consoleIconSize,
                  ),
                  SizedBox(width: surfaces.consoleInlineGap),
                  Expanded(
                    child: Text(
                      strings.text(warning),
                      style: style.text.consoleRowDescription.copyWith(
                        color: style.colors.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

List<String> _graphicsWarnings(WidgetRef ref, Set<QuickSubMenu> subMenus) {
  final values = ref.watch(quickEnhancementsProvider);
  final scalingFilter = ref.watch(
    perfMenuProvider.select((p) => p.display.scalingFilter),
  );
  final warnings = <String>[];
  if (scalingFilter == ScalingFilter.fsr &&
      subMenus.contains(QuickSubMenu.optiscaler)) {
    warnings.add(
      'Gamescope FSR and OptiScaler are both active: set Gamescope Image filter to Smooth to avoid double upscaling.',
    );
  }
  final makoFgOn =
      subMenus.contains(QuickSubMenu.mako) &&
      values.isOn(mako_mod.makoLoad) &&
      values[mako_mod.makoOutput] != 'off';
  final optiFgValue = values[opti_mod.optiscalerFrameGen];
  final optiFgOn =
      subMenus.contains(QuickSubMenu.optiscaler) &&
      (optiFgValue == 'optifg' || optiFgValue == 'nukems');
  if (makoFgOn && optiFgOn) {
    warnings.add(
      'MAKO and OptiScaler frame generation are both active: disable one to avoid double frame generation.',
    );
  }
  return warnings;
}
