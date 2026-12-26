// Quick menu: one console-style panel on the right edge with three tabs
// matching `QuickSettingsDrawer.tsx` 1:1:
// - Tab 1 (Controls / Réglages rapides): Écran et audio, Connexions (3-col
//   radios + full-width WireGuard), Confort et capteurs (2×2 grid).
// - Tab 2 (Graphics / Graphismes): pipeline micro-bar, exclusive accordions
//   (OptiScaler then MAKO), divider, Filtre Gamescope et stats.
// - Tab 3 (Performance): scope selector, live CPU/GPU telemetry, Alimentation
//   et cadence, Avancé (CPU & GPU).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/battery_eco_controller.dart';
import 'package:switch_launcher/src/features/battery/models/battery_eco_state.dart';
import 'package:switch_launcher/src/features/battery/presentation/system_status_strip.dart';
import 'package:switch_launcher/src/features/help/help_bubble.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/game_usage_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_ui_prefs_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_graphics_tab.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_local_controls.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_perf_tab.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_row.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_tiles.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// What the panel itself depends on: which lines exist and the profile header.
/// Values are watched by each line so a volume step rebuilds only its own row.
final _structureProvider = Provider.autoDispose((ref) {
  final advancedOpen = ref.watch(
    quickMenuStateProvider.select((m) => m?.advancedOpen ?? false),
  );
  final missing = ref.watch(missingEnhancementsProvider);
  final subMenus = {
    if (!missing.containsKey('mako')) QuickSubMenu.mako,
    if (!missing.containsKey('optiscaler')) QuickSubMenu.optiscaler,
  };
  final machine = ref.watch(quickMachineProvider);
  final perf = machine.perf;
  final settings = machine.settings;
  final lines = quickLines(
    machine,
    pins: ref.watch(quickPinsProvider),
    advancedOpen: advancedOpen,
  );
  final ecoActive = ref.watch(
    batteryEcoStateProvider.select((s) => s is BatteryEcoActive),
  );
  return (
    lines: ValueList([for (final line in lines) ValueList(line)]),
    subMenus: ValueList(subMenus.toList()),
    hasGame: perf.hasGame,
    appTitle: perf.appTitle,
    hasOverride: perf.hasOverride,
    ecoActive: ecoActive,
    scalingFilter: perf.display.scalingFilter,
    hasAudioOutput: machine.available(QuickRow.audioOutput),
    hasWireGuard: machine.available(QuickRow.wireGuard),
    airplane: machine.radios.airplane ?? false,
    hasTouchpad: machine.available(QuickRow.touchpad),
    hasGyroscope: machine.available(QuickRow.gyroscope),
    hasScalingFilter: machine.available(QuickRow.scalingFilter),
    hasSharpness: machine.available(QuickRow.sharpness),
    hasOverlay: machine.available(QuickRow.overlay),
    hasPerformance: machine.available(QuickRow.performance),
    hasTdp: machine.available(QuickRow.tdp),
    hasFpsLimit: machine.available(QuickRow.fpsLimit),
    hasGpuClock: machine.available(QuickRow.gpuClock),
    hasCpuBoost: machine.available(QuickRow.cpuBoost),
    hasSmt: machine.available(QuickRow.smt),
    hasCpuCores: machine.available(QuickRow.cpuCores),
    hasEpp: machine.available(QuickRow.epp),
    hasGyroMode: machine.available(QuickRow.gyroMode),
    tdpWatts: settings.tdp?.current,
    fpsLimit: perf.display.fpsLimit,
  );
});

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
                expandedGraphics: m.expandedGraphics,
                graphicsExpertsOpen: m.graphicsExpertsOpen,
                tab: m.tab,
                help: m.help,
              ),
      ),
    );
    if (menu == null) return const ModalPresence(child: null);
    if (menu.help case final help?) {
      return ModalPresence(child: HelpBubblePanel(help: help));
    }
    final structure = ref.watch(_structureProvider);
    final (
      :lines,
      :subMenus,
      :hasGame,
      :appTitle,
      :hasOverride,
      :ecoActive,
      :scalingFilter,
      :hasAudioOutput,
      :hasWireGuard,
      :airplane,
      :hasTouchpad,
      :hasGyroscope,
      :hasScalingFilter,
      :hasSharpness,
      :hasOverlay,
      :hasPerformance,
      :hasTdp,
      :hasFpsLimit,
      :hasGpuClock,
      :hasCpuBoost,
      :hasSmt,
      :hasCpuCores,
      :hasEpp,
      :hasGyroMode,
      :tdpWatts,
      :fpsLimit,
    ) = structure;
    ref.watch(connectivityFollowerProvider);
    ref.watch(wireGuardFollowerProvider);
    final usage = ref.watch(gameUsageProvider.select((u) => u != null));
    final layout = (
      menu.advancedOpen,
      menu.expandedGraphics,
      menu.graphicsExpertsOpen,
      lines,
      usage,
    );
    final isPerfTab = menu.tab == QuickMenuTab.performance;
    final isGraphicsTab = menu.tab == QuickMenuTab.graphics;
    final subMenuSet = subMenus.toSet();
    final panel = ModalScope(
      builder: (context) {
        final strings = context.launcher.strings;
        final style = context.style;
        final modal = style.modal;
        final surfaces = style.surfaces;

        Widget line(List<QuickItem> rows, {bool? open}) => rows.first.isTile
            ? QuickToggleTiles(rows: rows.cast<QuickRow>(), layout: layout)
            : QuickRowItem(
                row: rows.first,
                open: open ?? menu.advancedOpen,
                layout: layout,
              );

        Widget sectionHeading(String title) => Padding(
          padding: EdgeInsets.only(bottom: surfaces.consoleSmallGap),
          child: ConsoleSectionLabel(title),
        );

        // Locate real backend lines for Tab 1.
        final brightnessLine = _findLine(lines, QuickRow.brightness);
        final volumeLine = _findLine(lines, QuickRow.volume);
        final audioOutputLine = _findLine(lines, QuickRow.audioOutput);
        final radioLine = lines
            .where((l) => l.first is QuickRow && (l.first as QuickRow).isRadio)
            .firstOrNull;
        final wireGuardLine = _findLine(lines, QuickRow.wireGuard);
        final sensorRows = [
          if (hasTouchpad) QuickRow.touchpad,
          if (hasGyroscope) QuickRow.gyroscope,
        ];

        final tabTitle = strings.text(
          isGraphicsTab
              ? 'Graphics'
              : isPerfTab
              ? 'Performance'
              : 'Quick settings',
        );
        final tabSubtitle = isGraphicsTab
            ? (strings.isFrench
                  ? 'Chaîne OptiScaler / MAKO, mise à l’échelle et stats'
                  : 'OptiScaler / MAKO chain, scaling and stats')
            : isPerfTab
            ? (hasGame
                  ? '${appTitle ?? ''} · ${hasOverride ? (strings.isFrench ? 'Profil personnalisé' : 'Custom profile') : (strings.isFrench ? 'Identique au défaut' : 'Same as default')}'
                  : (strings.isFrench
                        ? 'Profil par défaut appliqué à tous les jeux'
                        : 'Default profile applied to all games'))
            : (strings.isFrench
                  ? 'Écran, audio, connexions et capteurs'
                  : 'Screen, audio, connections and sensors');

        return ModalPanel(
          placement: ModalPlacement.right,
          statusStrip: const SystemStatusStrip(),
          sideRail: _QuickTabRail(tab: menu.tab),
          panelKey: const ValueKey('quick-panel'),
          bodyPadding: modal.quickBodyPadding,
          header: ModalHeader(
            padding: modal.quickHeaderPadding,
            leading: Icon(
              isGraphicsTab
                  ? Icons.monitor_rounded
                  : isPerfTab
                  ? Icons.speed_rounded
                  : Icons.tune_rounded,
              color: style.colors.accent,
              size: modal.quickHeaderIconSize,
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(
                        tabTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.dialogTitle,
                      ),
                    ),
                    if (isPerfTab) ...[
                      SizedBox(width: surfaces.consoleInlineGap),
                      _PerfSummaryText(
                        hasTdp: hasTdp,
                        tdpWatts: tdpWatts,
                        hasFpsLimit: hasFpsLimit,
                        fpsLimit: fpsLimit,
                      ),
                    ],
                  ],
                ),
                SizedBox(height: surfaces.consoleSmallGap / 2),
                Text(
                  tabSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowDescription,
                ),
              ],
            ),
          ),
          body: [
            if (isGraphicsTab)
              ...buildGraphicsTabBody(
                context: context,
                ref: ref,
                subMenus: subMenuSet,
                expanded: menu.expandedGraphics,
                expertsOpen: menu.graphicsExpertsOpen,
                scalingFilter: scalingFilter,
                hasScalingFilter: hasScalingFilter,
                hasSharpness: hasSharpness,
                hasOverlay: hasOverlay,
                layout: layout,
              )
            else if (isPerfTab)
              ..._buildPerformanceTab(
                context: context,
                lines: lines,
                hasGame: hasGame,
                appTitle: appTitle,
                ecoActive: ecoActive,
                hasOverride: hasOverride,
                hasPerformance: hasPerformance,
                hasTdp: hasTdp,
                hasFpsLimit: hasFpsLimit,
                hasGpuClock: hasGpuClock,
                hasCpuBoost: hasCpuBoost,
                hasSmt: hasSmt,
                hasCpuCores: hasCpuCores,
                hasEpp: hasEpp,
                hasGyroMode: hasGyroMode,
                layout: layout,
              )
            else ...[
              // TAB 1: Réglages rapides (Écran et audio, Connexions, Confort et capteurs)
              sectionHeading(strings.text('Screen & audio')),
              if (brightnessLine != null) line(brightnessLine),
              if (volumeLine != null) line(volumeLine),
              if (hasAudioOutput && audioOutputLine != null)
                line(audioOutputLine)
              else
                const LocalAudioOutputStepper(),

              SizedBox(height: surfaces.consoleSmallGap),
              const Rule(),
              SizedBox(height: surfaces.consoleSmallGap),

              sectionHeading(strings.text('Connections')),
              if (radioLine != null) line(radioLine),
              if (hasWireGuard && wireGuardLine != null)
                QuickWireGuardRow(layout: layout)
              else
                LocalWireGuardRow(airplane: airplane),

              SizedBox(height: surfaces.consoleSmallGap),
              const Rule(),
              SizedBox(height: surfaces.consoleSmallGap),

              sectionHeading(
                strings.isFrench
                    ? 'Confort et capteurs'
                    : 'Comfort and sensors',
              ),
              // Row 1: Mode nuit + Microphone (2-col grid, synced via quickUiPrefsProvider)
              Padding(
                padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
                child: Row(
                  children: [
                    Expanded(
                      child: LocalComfortTile(
                        icon: Icons.dark_mode_rounded,
                        offIcon: Icons.dark_mode_outlined,
                        label: strings.isFrench ? 'Mode nuit' : 'Night light',
                        select: (p) => p.nightLight,
                        onToggle: (n) => n.toggleNightLight(),
                      ),
                    ),
                    SizedBox(width: surfaces.consoleRowGap),
                    Expanded(
                      child: LocalComfortTile(
                        icon: Icons.mic_rounded,
                        offIcon: Icons.mic_off_rounded,
                        label: 'Microphone',
                        select: (p) => !p.micMuted,
                        onToggle: (n) => n.toggleMicMuted(),
                        offStatusLabel: strings.text('Muted'),
                      ),
                    ),
                  ],
                ),
              ),
              // Row 2: Pavé tactile + Gyroscope (real backend when available)
              if (sensorRows.length == 2)
                QuickToggleTiles(rows: sensorRows, layout: layout)
              else
                Padding(
                  padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
                  child: Row(
                    children: [
                      Expanded(
                        child: hasTouchpad
                            ? QuickToggleTiles(
                                rows: const [QuickRow.touchpad],
                                layout: layout,
                              )
                            : LocalComfortTile(
                                icon: Icons.touch_app_rounded,
                                offIcon: Icons.touch_app_outlined,
                                label: strings.text(
                                  quickRowLabels[QuickRow.touchpad]!,
                                ),
                                select: (p) => p.touchpad,
                                onToggle: (n) => n.toggleTouchpad(),
                              ),
                      ),
                      SizedBox(width: surfaces.consoleRowGap),
                      Expanded(
                        child: hasGyroscope
                            ? QuickToggleTiles(
                                rows: const [QuickRow.gyroscope],
                                layout: layout,
                              )
                            : LocalComfortTile(
                                icon: Icons.screen_rotation_rounded,
                                offIcon: Icons.screen_lock_rotation_rounded,
                                label: strings.text(
                                  quickRowLabels[QuickRow.gyroscope]!,
                                ),
                                select: (p) => p.gyroscope,
                                onToggle: (n) => n.toggleGyroscope(),
                              ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
          footer: _HintFooter(
            tab: menu.tab,
            subMenus: subMenuSet,
            hasProfile: hasPerformance || hasTdp,
            hasGame: hasGame,
            appTitle: appTitle,
            hasOverride: hasOverride,
          ),
        );
      },
    );
    return ModalPresence(child: panel);
  }
}

List<QuickItem>? _findLine(List<List<QuickItem>> lines, QuickRow target) =>
    lines.where((l) => l.first == target).firstOrNull;

List<Widget> _buildPerformanceTab({
  required BuildContext context,
  required List<List<QuickItem>> lines,
  required bool hasGame,
  required String? appTitle,
  required bool ecoActive,
  required bool hasOverride,
  required bool hasPerformance,
  required bool hasTdp,
  required bool hasFpsLimit,
  required bool hasGpuClock,
  required bool hasCpuBoost,
  required bool hasSmt,
  required bool hasCpuCores,
  required bool hasEpp,
  required bool hasGyroMode,
  required Object layout,
}) {
  final style = context.style;
  final surfaces = style.surfaces;
  final strings = context.launcher.strings;
  final onTouch = TouchInput.maybeOf(context);
  final gap = surfaces.consoleRowGap;

  Widget row(QuickRow target) =>
      QuickRowItem(row: target, open: true, layout: layout);

  return [
    // Scope segmented control: Profil par défaut | <Jeu>
    Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: ConsoleSegmentedControl<bool>(
        options: [
          ConsoleSegmentedOption(
            value: false,
            label: strings.text('Default profile'),
          ),
          ConsoleSegmentedOption(
            value: true,
            label: hasGame && (appTitle?.isNotEmpty ?? false)
                ? appTitle!
                : strings.text('Game profile'),
          ),
        ],
        value: hasGame,
        onChanged: onTouch == null || !hasGame
            ? null
            : (_) => onTouch(const TouchKey(NavKey.y)),
      ),
    ),
    if (ecoActive || hasOverride)
      Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleSmallGap),
        child: Row(
          children: [
            if (ecoActive) StatusChip(label: strings.text('Battery eco')),
            if (ecoActive && hasOverride)
              SizedBox(width: style.modal.sliderGap),
            if (hasOverride) StatusChip(label: strings.text('Modified')),
          ],
        ),
      ),

    // Live telemetry section (real readings or iso placeholder)
    const QuickPerfTab(),

    SizedBox(height: surfaces.consoleSmallGap),
    const Rule(),
    SizedBox(height: surfaces.consoleSmallGap),

    // Alimentation et cadence
    Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleSmallGap),
      child: ConsoleSectionLabel(
        strings.isFrench ? 'Alimentation et cadence' : 'Power and pacing',
      ),
    ),
    if (hasPerformance && _findLine(lines, QuickRow.performance) != null)
      row(QuickRow.performance)
    else
      const LocalPowerModeSegments(),
    if (hasTdp && _findLine(lines, QuickRow.tdp) != null)
      row(QuickRow.tdp)
    else
      const LocalTdpSlider(),
    if (hasFpsLimit && _findLine(lines, QuickRow.fpsLimit) != null)
      row(QuickRow.fpsLimit)
    else
      const LocalFpsStepper(),
    const LocalRefreshStepper(),

    SizedBox(height: surfaces.consoleSmallGap),
    const Rule(),
    SizedBox(height: surfaces.consoleSmallGap),

    // Avancé (CPU & GPU)
    Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleSmallGap),
      child: ConsoleSectionLabel(
        strings.isFrench ? 'Avancé (CPU & GPU)' : 'Advanced (CPU & GPU)',
      ),
    ),
    if (hasGpuClock && _findLine(lines, QuickRow.gpuClock) != null)
      row(QuickRow.gpuClock)
    else
      const LocalGpuClockControls(),
    if (hasCpuBoost && _findLine(lines, QuickRow.cpuBoost) != null)
      row(QuickRow.cpuBoost)
    else
      LocalToggleRow(
        label: 'CPU Boost',
        select: (p) => p.cpuBoost,
        onToggle: (n) => n.toggleCpuBoost(),
      ),
    if (hasSmt && _findLine(lines, QuickRow.smt) != null)
      row(QuickRow.smt)
    else
      LocalToggleRow(
        label: 'SMT (multithreading)',
        select: (p) => p.smt,
        onToggle: (n) => n.toggleSmt(),
      ),
    const LocalHalfRateShadingToggle(),
    if (hasCpuCores && _findLine(lines, QuickRow.cpuCores) != null)
      row(QuickRow.cpuCores),
    if (hasEpp && _findLine(lines, QuickRow.epp) != null) row(QuickRow.epp),
    if (hasGyroMode && _findLine(lines, QuickRow.gyroMode) != null)
      row(QuickRow.gyroMode),
  ];
}

class _PerfSummaryText extends ConsumerWidget {
  const _PerfSummaryText({
    required this.hasTdp,
    required this.tdpWatts,
    required this.hasFpsLimit,
    required this.fpsLimit,
  });

  final bool hasTdp;
  final int? tdpWatts;
  final bool hasFpsLimit;
  final int? fpsLimit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final effectiveTdp = hasTdp
        ? (tdpWatts ?? 15)
        : ref.watch(quickUiPrefsProvider.select((p) => p.tdpWatts));
    final effectiveFps = hasFpsLimit
        ? (fpsLimit ?? 0)
        : ref.watch(quickUiPrefsProvider.select((p) => p.fpsLimit));
    final fpsText = effectiveFps == 0
        ? (strings.isFrench ? 'Illimité' : 'No limit')
        : '$effectiveFps ${strings.isFrench ? 'IPS' : 'FPS'}';
    return Text(
      '$effectiveTdp W · $fpsText',
      style: context.style.text.consoleSubtitleMono,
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
        child: ConsoleGlyph(label: label),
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
                          QuickMenuTab.controls => Icons.tune_rounded,
                          QuickMenuTab.graphics => Icons.monitor_rounded,
                          QuickMenuTab.performance => Icons.speed_rounded,
                        },
                        size: modal.quickRailIconSize,
                        color: item == tab
                            ? style.colors.accent
                            : style.colors.muted,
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

/// The button hints: `L/R Onglet` · `Y <Profil>` · `B Fermer` (plus context
/// action hint when focused on a toggle/accordion row).
class _HintFooter extends ConsumerWidget {
  const _HintFooter({
    required this.tab,
    required this.subMenus,
    required this.hasProfile,
    required this.hasGame,
    required this.appTitle,
    required this.hasOverride,
  });

  final QuickMenuTab tab;
  final Set<QuickSubMenu> subMenus;
  final bool hasProfile;
  final bool hasGame;
  final String? appTitle;
  final bool hasOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final profileLabel = hasGame
        ? strings.text('Default profile')
        : (appTitle?.isNotEmpty ?? false)
        ? appTitle!
        : strings.text('Game profile');
    if (tab == QuickMenuTab.graphics && subMenus.isEmpty) {
      return ModalHintFooter(
        hints: [
          ControllerHint(button: 'L/R', label: strings.text('Tab')),
          if (hasProfile) ControllerHint(button: 'Y', label: profileLabel),
          if (hasOverride)
            ControllerHint(button: 'X', label: strings.text('Reset')),
          ControllerHint(button: 'B', label: strings.text('Close')),
        ],
      );
    }
    final (:action, :hasHelp) = ref.watch(
      quickMenuStateProvider.select((m) {
        final selected = m?.selected;
        final ({String button, String label})? act = switch (selected) {
          final item? when item.isTile => (button: 'A', label: 'Toggle'),
          final item? when isQuickToggleItem(item) => (
            button: 'A',
            label: 'Toggle',
          ),
          QuickRow.advanced => (
            button: 'A',
            label: m!.advancedOpen ? 'Collapse' : 'Open',
          ),
          final QuickSectionToggle toggle => () {
            if (toggle.subMenu case final sub?) {
              final open =
                  resolveExpandedGraphics(subMenus, m!.expandedGraphics) == sub;
              return (button: 'A', label: open ? 'Collapse' : 'Open');
            }
            return (
              button: 'A',
              label: m!.graphicsExpertsOpen ? 'Collapse' : 'Open',
            );
          }(),
          final item? when item is QuickPin || item is QuickRow => (
            button: ControllerButtonGlyph.leftRight,
            label: 'Adjust',
          ),
          _ => null,
        };
        return (
          action: act,
          hasHelp: m != null && quickRowHelp(m.selected) != null,
        );
      }),
    );
    return ModalHintFooter(
      hints: [
        ControllerHint(button: 'L/R', label: strings.text('Tab')),
        if (hasHelp) ControllerHint(button: '+', label: strings.text('Help')),
        if (hasProfile) ControllerHint(button: 'Y', label: profileLabel),
        if (hasOverride)
          ControllerHint(button: 'X', label: strings.text('Reset')),
        if (action != null)
          ControllerHint(
            button: action.button,
            label: strings.text(action.label),
          ),
        ControllerHint(button: 'B', label: strings.text('Close')),
      ],
    );
  }
}
