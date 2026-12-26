// Graphics tab of the quick menu (iso-mockup screenshot 06):
// active pipeline micro-bar (`OptiScaler · Auto → MAKO · Off`), exclusive
// engine accordions using Phase 1 ConsoleCard styling, segmented controls in
// dynamic accent, and danger-styled conflict warnings.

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
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_local_controls.dart';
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
      return (label: strings.text('Off'), active: false);
    }
    return (
      label: strings.text(mako_mod.makoOutput.choice(output).label),
      active: true,
    );
  }(),
  QuickSubMenu.optiscaler => () {
    final upscaler = values[opti_mod.optiscalerUpscaler];
    final ratio = values[opti_mod.optiscalerQuality];
    final upLabel = upscaler == 'auto'
        ? strings.text('Auto')
        : strings.text(opti_mod.optiscalerUpscaler.choice(upscaler).label);
    final ratioShort = switch (ratio) {
      'auto' => null,
      _ => '${strings.isFrench ? ratio.replaceAll('.', ',') : ratio}×',
    };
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

/// One-line visual summary of the active graphics chain:
/// `OptiScaler · Auto  →  MAKO · Off`.
class QuickPipelineBar extends ConsumerWidget {
  const QuickPipelineBar({super.key, required this.subMenus});

  final Set<QuickSubMenu> subMenus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final values = ref.watch(quickEnhancementsProvider);
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;

    final stages = <({String engine, String value, bool active})>[
      if (subMenus.contains(QuickSubMenu.optiscaler))
        () {
          final s = _engineSummary(QuickSubMenu.optiscaler, values, strings);
          return (engine: 'OptiScaler', value: s.label, active: s.active);
        }(),
      if (subMenus.contains(QuickSubMenu.mako))
        () {
          final s = _engineSummary(QuickSubMenu.mako, values, strings);
          return (engine: 'MAKO', value: s.label, active: s.active);
        }(),
    ];
    if (stages.isEmpty) return const SizedBox.shrink();

    final anyActive = stages.any((s) => s.active);
    return Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
      child: ConsoleCard(
        child: Row(
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              color: anyActive ? style.colors.accent : style.colors.muted,
              size: surfaces.consoleIconSize,
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Expanded(
              child: Wrap(
                spacing: surfaces.consoleSmallGap,
                runSpacing: surfaces.consoleSmallGap,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final (index, stage) in stages.indexed) ...[
                    if (index > 0)
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: style.colors.textSubtle,
                        size: style.modal.quickPipelineArrowSize,
                      ),
                    Text(
                      '${stage.engine} · ${stage.value}',
                      style: style.text.consoleSubtitleMono.copyWith(
                        color: stage.active
                            ? style.colors.accent
                            : style.colors.muted,
                      ),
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

/// Focusable accordion header for a graphics engine (MAKO or OptiScaler),
/// displaying its title, role subtitle, live status summary and chevron.
class QuickGraphicsAccordionHeader extends ConsumerWidget {
  const QuickGraphicsAccordionHeader({
    super.key,
    required this.subMenu,
    required this.open,
    required this.layout,
  });

  final QuickSubMenu subMenu;
  final bool open;
  final Object layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toggle = QuickSectionToggle.forSubMenu(subMenu);
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == toggle),
    );
    final values = ref.watch(quickEnhancementsProvider);
    final appId = ref.watch(perfMenuProvider.select((p) => p.appId));
    final makoLive =
        appId == null ||
        ref.read(enhancementSessionProvider).isLoaded(mako_mod.mako, appId);
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final summary = _engineSummary(subMenu, values, strings);

    final row = Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
      child: ConsoleCard(
        focused: highlighted,
        active: summary.active && !open,
        child: Row(
          children: [
            Icon(
              quickIcon(toggle),
              color: open || summary.active
                  ? style.colors.accent
                  : style.colors.muted,
              size: surfaces.consoleIconSize,
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    subMenu.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowLabel,
                  ),
                  Text(
                    strings.text(
                      _engineSubtitleKey(subMenu, makoLive: makoLive),
                    ),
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
              style: style.text.consoleValue.copyWith(
                color: summary.active
                    ? style.colors.accent
                    : style.colors.muted,
              ),
            ),
            SizedBox(width: surfaces.consoleSmallGap),
            Icon(
              open ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
              color: highlighted ? style.colors.accent : style.colors.muted,
              size: surfaces.consoleChevronSize,
            ),
          ],
        ),
      ),
    );

    final touchable = Touchable(
      target: TouchItem(TouchArea.choice, toggle),
      child: row,
    );
    return QuickReveal(
      active: highlighted,
      layout: (toggle, layout),
      child: touchable,
    );
  }
}

/// Builds the full-height body children of the Graphics tab matching
/// `QuickSettingsDrawer.tsx`:
/// pipeline bar, conflict warnings, exclusive engine accordions (OptiScaler
/// then MAKO), divider, and Gamescope filter & stats section.
List<Widget> buildGraphicsTabBody({
  required BuildContext context,
  required WidgetRef ref,
  required Set<QuickSubMenu> subMenus,
  required QuickSubMenu? expanded,
  required bool expertsOpen,
  required ScalingFilter? scalingFilter,
  required bool hasScalingFilter,
  required bool hasSharpness,
  required bool hasOverlay,
  required Object layout,
}) {
  final style = context.style;
  final modal = style.modal;
  final surfaces = style.surfaces;
  final strings = context.launcher.strings;

  final gamescopeSection = <Widget>[
    SizedBox(height: surfaces.consoleSmallGap),
    const Rule(),
    SizedBox(height: surfaces.consoleSmallGap),
    Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleSmallGap),
      child: ConsoleSectionLabel(
        strings.isFrench
            ? 'Filtre Gamescope et stats'
            : 'Gamescope filter & stats',
      ),
    ),
    if (hasScalingFilter) ...[
      QuickRowItem(row: QuickRow.scalingFilter, open: false, layout: layout),
      if ((scalingFilter == ScalingFilter.fsr ||
              scalingFilter == ScalingFilter.nis) &&
          hasSharpness)
        QuickRowItem(row: QuickRow.sharpness, open: false, layout: layout)
      else if (scalingFilter == ScalingFilter.fsr)
        const LocalFsrSharpnessSlider(),
    ] else
      const LocalGamescopeFilterControls(),
    if (hasOverlay)
      QuickRowItem(row: QuickRow.overlay, open: false, layout: layout)
    else
      const LocalOverlaySegments(),
    LocalToggleRow(
      label: 'HDR',
      select: (p) => p.hdr,
      onToggle: (n) => n.toggleHdr(),
    ),
  ];

  if (subMenus.isEmpty) {
    return [
      Padding(
        padding: modal.sectionPadding,
        child: Text(
          strings.text('No graphics enhancements detected'),
          style: style.text.bodyMuted,
        ),
      ),
      ...gamescopeSection,
    ];
  }

  final warnings = _graphicsWarnings(
    ref,
    subMenus: subMenus,
    scalingFilter: scalingFilter,
  );
  final openEngine = resolveExpandedGraphics(subMenus, expanded);
  // Match QuickSettingsDrawer.tsx order: OptiScaler first, then MAKO.
  final ordered = [
    if (subMenus.contains(QuickSubMenu.optiscaler)) QuickSubMenu.optiscaler,
    if (subMenus.contains(QuickSubMenu.mako)) QuickSubMenu.mako,
  ];

  Widget buildAccordion(QuickSubMenu sub) {
    final isOpen = sub == openEngine;
    final header = QuickGraphicsAccordionHeader(
      subMenu: sub,
      open: isOpen,
      layout: layout,
    );
    if (!isOpen) return header;

    final essentials = <QuickPin>[];
    final experts = <QuickPin>[];
    for (final option in sub.enhancement.options) {
      if (option.globalOnly) continue;
      if (option.advanced) {
        experts.add(QuickPin(option));
      } else {
        essentials.add(QuickPin(option));
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Padding(
          padding: EdgeInsets.only(left: surfaces.consoleInlineGap),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final pin in essentials)
                QuickRowItem(
                  row: pin,
                  open: false,
                  layout: layout,
                  hideNextLaunchNote: true,
                ),
              if (experts.isNotEmpty) ...[
                QuickRowItem(
                  row: QuickSectionToggle.graphicsExperts,
                  open: expertsOpen,
                  layout: layout,
                ),
                if (expertsOpen)
                  for (final pin in experts)
                    QuickRowItem(
                      row: pin,
                      open: false,
                      layout: layout,
                      hideNextLaunchNote: true,
                    ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  return [
    QuickPipelineBar(subMenus: subMenus),
    for (final warning in warnings)
      Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
        child: ConsoleCard(
          danger: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_rounded,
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
    Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleSmallGap),
      child: ConsoleSectionLabel(strings.text('Graphics engines')),
    ),
    for (final sub in ordered) buildAccordion(sub),
    ...gamescopeSection,
  ];
}

List<String> _graphicsWarnings(
  WidgetRef ref, {
  required Set<QuickSubMenu> subMenus,
  required ScalingFilter? scalingFilter,
}) {
  final values = ref.watch(quickEnhancementsProvider);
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
