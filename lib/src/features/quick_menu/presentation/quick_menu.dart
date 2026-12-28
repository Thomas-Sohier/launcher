// Quick menu: the drawer on the right edge. An icon rail (L / R) picks one of
// three tabs; each is a header and the sections of [quickSectionsProvider],
// which the keys walk too.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/battery_eco_controller.dart';
import 'package:switch_launcher/src/features/battery/models/battery_eco_state.dart';
import 'package:switch_launcher/src/features/battery/presentation/system_status_strip.dart';
import 'package:switch_launcher/src/features/connectivity/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/help/help_bubble.dart';
import 'package:switch_launcher/src/features/quick_menu/application/game_usage_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_energy.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_advice_card.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_graphics_tab.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_perf_tab.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_row.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_tiles.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class QuickMenu extends ConsumerWidget {
  const QuickMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = ref.watch(
      quickMenuStateProvider.select(
        (m) => m == null
            ? null
            : (
                advancedOpen: m.advancedOpen,
                expertsOpen: m.graphicsExpertsOpen,
                tab: m.tab,
                help: m.help,
              ),
      ),
    );
    if (menu == null) return const ModalPresence(child: null);
    if (menu.help case final help?) {
      return ModalPresence(child: HelpBubblePanel(help: help));
    }
    ref
      ..watch(connectivityFollowerProvider)
      ..watch(wireGuardFollowerProvider);
    final content = ref.watch(quickSectionsProvider);
    // The game's figures push the rows below them. Sampled on that tab only.
    final usage =
        menu.tab == QuickMenuTab.performance &&
        ref.watch(gameUsageProvider.select((u) => u != null));
    final advice = menu.tab == QuickMenuTab.performance
        ? ref.watch(quickAdviceProvider.select((a) => a.length))
        : 0;
    final layout = (content, usage, advice);
    return ModalPresence(
      child: ModalScope(
        builder: (context) => ModalPanel(
          placement: ModalPlacement.right,
          statusStrip: const SystemStatusStrip(),
          sideRail: _QuickTabRail(tab: menu.tab),
          panelKey: const ValueKey('quick-panel'),
          bodyPadding: context.style.modal.quickContentPadding,
          header: _Header(tab: menu.tab),
          body: [
            if (menu.tab == QuickMenuTab.graphics) ...[
              SizedBox(height: context.style.modal.quickBlockGap),
              const QuickPipelineBar(),
              const QuickGraphicsWarnings(),
            ],
            for (final (index, section) in content.sections.indexed)
              _Section(
                section: section,
                first: index == 0,
                advancedOpen: menu.advancedOpen,
                expertsOpen: menu.expertsOpen,
                layout: layout,
              ),
          ],
          footer: const _HintFooter(),
        ),
      ),
    );
  }
}

/// One titled group of rows, after a rule when the design has one.
class _Section extends StatelessWidget {
  const _Section({
    required this.section,
    required this.first,
    required this.advancedOpen,
    required this.expertsOpen,
    required this.layout,
  });

  final QuickSectionLines section;
  final bool first;
  final bool advancedOpen;
  final bool expertsOpen;
  final Object layout;

  static const _titles = <QuickSection, String>{
    QuickSection.screenAudio: 'Screen & audio',
    QuickSection.connections: 'Connections',
    QuickSection.comfort: 'Comfort and sensors',
    QuickSection.pins: 'Pinned options',
    QuickSection.engines: 'Graphics engines',
    QuickSection.gamescope: 'Gamescope filter and stats',
    QuickSection.power: 'Power and pacing',
    QuickSection.advanced: 'Advanced (CPU & GPU)',
  };

  @override
  Widget build(BuildContext context) {
    final (section: id, :lines) = section;
    final modal = context.style.modal;
    final gap = context.style.surfaces.consoleRowGap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: modal.quickBlockGap),
        if (!first) ...[const Rule(), SizedBox(height: modal.quickBlockGap)],
        if (_titles[id] case final title?) ...[
          ConsoleSectionLabel(context.launcher.strings.text(title)),
          SizedBox(height: gap),
        ],
        for (final (index, child)
            in (id == QuickSection.engines ? _engines() : _rows()).indexed) ...[
          if (index > 0) SizedBox(height: gap),
          child,
        ],
        if (id == QuickSection.scope) const QuickPerfTab(),
        if (id == QuickSection.power) const QuickAdviceCard(),
      ],
    );
  }

  Iterable<Widget> _rows() sync* {
    for (final (index, line) in section.lines.indexed) {
      yield line.first.isTile
          ? QuickToggleTiles(rows: line.cast<QuickRow>(), layout: layout)
          : QuickRowItem(
              row: line.first,
              open: advancedOpen,
              layout: layout,
              first: first && index == 0,
            );
    }
  }

  /// The lines under an engine's header belong to it.
  Iterable<Widget> _engines() sync* {
    final items = [for (final line in section.lines) line.first];
    for (final sub in QuickSubMenu.values) {
      final start = items.indexOf(QuickSectionToggle.forSubMenu(sub));
      yield QuickEngine(
        subMenu: sub,
        lines: [
          ...items
              .skip(start + 1)
              .takeWhile((i) => i is! QuickSectionToggle || i.subMenu == null),
        ],
        expertsOpen: expertsOpen,
        layout: layout,
        first: first && start == 0,
      );
    }
  }
}

/// Title and subtitle of the tab; the Performance one says whose settings are
/// shown and sums them up.
class _Header extends ConsumerWidget {
  const _Header({required this.tab});

  final QuickMenuTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style;
    final strings = context.launcher.strings;
    final surfaces = style.surfaces;
    var subtitle = strings.text(switch (tab) {
      QuickMenuTab.controls => 'Screen, audio, connections and sensors',
      QuickMenuTab.graphics => 'OptiScaler / MAKO chain, scaling and stats',
      QuickMenuTab.performance => 'Default profile applied to all games',
    });
    var summary = '';
    var eco = false;
    if (tab == QuickMenuTab.performance) {
      final (:game, :modified, :fps) = ref.watch(
        perfMenuProvider.select(
          (p) => (
            game: p.targetAppId == null ? null : p.appTitle ?? '',
            modified: p.hasOverride,
            fps: p.display.fpsLimit,
          ),
        ),
      );
      final watts = ref.watch(
        quickSettingsProvider.select((s) => s.tdp?.current),
      );
      eco = ref.watch(
        batteryEcoStateProvider.select((s) => s is BatteryEcoActive),
      );
      if (game != null) {
        subtitle = [
          if (game.isNotEmpty) game,
          strings.text(modified ? 'Custom profile' : 'Same as default'),
        ].join(' · ');
      }
      summary = [
        if (watts != null) '$watts W',
        if (fps != null) quickFps(strings, fps),
      ].join(' · ');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                strings.text(switch (tab) {
                  QuickMenuTab.controls => 'Quick settings',
                  QuickMenuTab.graphics => 'Graphics',
                  QuickMenuTab.performance => 'Performance',
                }),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.quickMenuTitle,
              ),
            ),
            if (summary.isNotEmpty)
              Text(summary, style: style.text.quickReading),
          ],
        ),
        SizedBox(height: surfaces.consoleHairGap),
        Row(
          children: [
            Expanded(
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.quickMenuSubtitle,
              ),
            ),
            if (eco) StatusChip(label: strings.text('Battery eco')),
          ],
        ),
      ],
    );
  }
}

class _QuickTabRail extends StatelessWidget {
  const _QuickTabRail({required this.tab});

  final QuickMenuTab tab;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    Widget shoulder(String label, NavKey key) => Touchable(
      target: TouchKey(key),
      child: Padding(
        padding: modal.quickRailShoulderPadding,
        child: Text(label, style: style.text.quickRailKey),
      ),
    );
    return Container(
      width: modal.quickRailWidth,
      padding: modal.quickRailPadding,
      decoration: style.surfaces.quickRail,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          shoulder('L', NavKey.l),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, item) in QuickMenuTab.values.indexed) ...[
                if (index > 0) SizedBox(height: modal.quickRailGap),
                Semantics(
                  selected: item == tab,
                  button: true,
                  label: strings.text(switch (item) {
                    QuickMenuTab.controls => 'Controls',
                    QuickMenuTab.graphics => 'Graphics',
                    QuickMenuTab.performance => 'Performance',
                  }),
                  child: Touchable(
                    target: TouchItem(TouchArea.choice, item),
                    child: AnimatedContainer(
                      duration: context.motion.fast,
                      width: modal.quickRailButtonSize,
                      height: modal.quickRailButtonSize,
                      alignment: Alignment.center,
                      decoration: style.surfaces.quickRailButton(
                        active: item == tab,
                      ),
                      child: Icon(
                        switch (item) {
                          QuickMenuTab.controls =>
                            LucideIcons.slidersHorizontal,
                          QuickMenuTab.graphics => LucideIcons.monitorCog,
                          QuickMenuTab.performance => LucideIcons.gauge,
                        },
                        size: modal.quickRailIconSize,
                        color: item == tab
                            ? style.colors.accent
                            : style.colors.tileStatus,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          shoulder('R', NavKey.r),
        ],
      ),
    );
  }
}

/// `L/R Tab`, `Y <profile>`, `B Close`, spread over the width; the help on a
/// row that has one, the reset on the profile row of a changed game.
class _HintFooter extends ConsumerWidget {
  const _HintFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final style = context.style;
    final (:hasGame, :target, :title, :modified) = ref.watch(
      perfMenuProvider.select(
        (p) => (
          hasGame: p.hasGame,
          target: p.targetAppId,
          title: p.appTitle,
          modified: p.hasOverride,
        ),
      ),
    );
    final (:hasHelp, :onScope) = ref.watch(
      quickMenuStateProvider.select(
        (m) => (
          hasHelp: m != null && quickRowHelp(m.selected) != null,
          onScope: m?.selected == QuickRow.scope,
        ),
      ),
    );
    final other = !hasGame || target != null
        ? strings.text('By default')
        : (title?.isNotEmpty ?? false)
        ? title!
        : strings.text('Game profile');
    final hints = [
      ControllerHint(button: 'L/R', label: strings.text('Tab')),
      if (hasHelp) ControllerHint(button: '+', label: strings.text('Help')),
      if (modified && onScope)
        ControllerHint(button: 'X', label: strings.text('Reset')),
      ControllerHint(button: 'Y', label: other),
      ControllerHint(button: 'B', label: strings.text('Close')),
    ];
    return Container(
      height: style.modal.quickFooterHeight,
      padding: style.modal.quickFooterPadding,
      decoration: style.surfaces.quickFooter,
      child: LayoutBuilder(
        // Spread out, or shrunk together when a long title does not fit.
        builder: (context, constraints) => FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: style.surfaces.consoleInlineGap,
              children: hints,
            ),
          ),
        ),
      ),
    );
  }
}
