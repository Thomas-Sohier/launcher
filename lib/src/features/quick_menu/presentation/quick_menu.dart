// Quick menu: one console-style panel on the right edge with two tabs:
// - Controls: brightness, volume, toggle tiles and performance profile.
// - Performance: live system telemetry (1s polling only while mounted).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/battery_eco_controller.dart';
import 'package:switch_launcher/src/features/battery/models/battery_eco_state.dart';
import 'package:switch_launcher/src/features/battery/presentation/system_status_strip.dart';
import 'package:switch_launcher/src/features/help/help_bubble.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/game_usage_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_perf_tab.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_row.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_tiles.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_usage.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// What the panel itself depends on: which lines exist and the profile header.
/// Values are watched by each line.
final _structureProvider = Provider.autoDispose((ref) {
  final advancedOpen = ref.watch(
    quickMenuStateProvider.select((m) => m?.advancedOpen ?? false),
  );
  final perf = ref.watch(perfMenuProvider);
  final lines = quickLines(
    ref.watch(quickSettingsProvider),
    perf,
    ref.watch(connectivityProvider),
    sensors: ref.watch(padSensorsProvider),
    audioRoutes: ref.watch(audioRoutesProvider),
    epp: ref.watch(eppStateProvider),
    pins: ref.watch(quickPinsProvider),
    advancedOpen: advancedOpen,
  );
  final ecoActive = ref.watch(
    batteryEcoStateProvider.select((s) => s is BatteryEcoActive),
  );
  return (
    lines: ValueList([for (final line in lines) ValueList(line)]),
    hasGame: perf.hasGame,
    appTitle: perf.appTitle,
    hasOverride: perf.hasOverride,
    ecoActive: ecoActive,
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
                loaded: m.loaded,
                tab: m.tab,
                // Advanced settings take the room of the upper block, which
                // folds to one line until the selection comes back to it.
                folded: m.advancedOpen && m.selected.inProfile,
                help: m.help,
              ),
      ),
    );
    if (menu == null) return const ModalPresence(child: null);
    if (menu.help case final help?) {
      return ModalPresence(child: HelpBubblePanel(help: help));
    }
    final (:lines, :hasGame, :appTitle, :hasOverride, :ecoActive) = ref.watch(
      _structureProvider,
    );
    ref.watch(connectivityFollowerProvider);
    // Only its appearing: each reading rebuilds its own line.
    final usage = ref.watch(gameUsageProvider.select((u) => u != null));
    // Advanced settings and new lines move the rows: reveal the selection.
    final layout = (menu.advancedOpen, lines, usage);
    final isPerfTab = menu.tab == QuickMenuTab.performance;
    final panel = ModalScope(
      builder: (context) {
        final strings = context.launcher.strings;
        final style = context.style;
        final modal = style.modal;
        Widget line(List<QuickItem> rows) => rows.first.isTile
            ? QuickToggleTiles(rows: rows.cast<QuickRow>(), layout: layout)
            : QuickRowItem(
                row: rows.first,
                open: menu.advancedOpen,
                layout: layout,
              );
        final top = [
          for (final l in lines)
            if (!l.first.inProfile) l,
        ];
        final profile = [
          for (final l in lines)
            if (l.first.inProfile) l,
        ];
        final basicProfile = [
          for (final l in profile)
            if (l.first != QuickRow.advanced &&
                !(l.first is QuickRow && (l.first as QuickRow).isAdvanced))
              l,
        ];
        final advancedHeader = [
          for (final l in profile)
            if (l.first == QuickRow.advanced) l,
        ];
        final advancedChildren = [
          for (final l in profile)
            if (l.first is QuickRow && (l.first as QuickRow).isAdvanced) l,
        ];
        final folded = menu.folded && top.isNotEmpty;

        return ModalPanel(
          placement: ModalPlacement.right,
          statusStrip: const SystemStatusStrip(),
          panelKey: const ValueKey('quick-panel'),
          fillBody: true,
          header: ModalHeader(
            padding: modal.quickHeaderPadding,
            leading: Icon(
              isPerfTab ? Icons.monitor_heart_rounded : Icons.tune_rounded,
              color: style.colors.accent,
              size: modal.quickHeaderIconSize,
            ),
            title: strings.text('Quick settings'),
          ),
          subHeader: _QuickTabBar(tab: menu.tab),
          body: [
            if (isPerfTab)
              const QuickPerfTab()
            else ...[
              _Unfold(
                child: folded
                    ? const QuickSummary()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [for (final l in top) line(l)],
                      ),
              ),
              if (profile.isNotEmpty || menu.loaded) ...[
                SizedBox(height: modal.sliderGap),
                const Rule(),
                Container(
                  margin: modal.quickInfoMargin,
                  padding: modal.quickInfoPadding,
                  decoration: style.surfaces.quickInfoCard,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SectionHeader(
                        hasGame: hasGame,
                        appTitle: appTitle,
                        hasOverride: hasOverride,
                        ecoActive: ecoActive,
                      ),
                      const QuickGameUsage(),
                    ],
                  ),
                ),
                if (profile.isEmpty)
                  Padding(
                    padding: modal.sectionPadding,
                    child: Text(
                      strings.text(
                        'Performance settings are not available on this machine',
                      ),
                      style: style.text.bodyMuted,
                    ),
                  ),
                for (final l in basicProfile) line(l),
                if (menu.advancedOpen && advancedChildren.isNotEmpty)
                  Expanded(
                    child: Container(
                      margin: modal.quickAdvancedMargin,
                      padding: modal.quickAdvancedPadding,
                      decoration: style.surfaces.quickAdvancedGroup,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final l in advancedHeader) line(l),
                          Padding(
                            padding: modal.quickAdvancedRuleMargin,
                            child: const Rule(),
                          ),
                          for (final l in advancedChildren) line(l),
                        ],
                      ),
                    ),
                  )
                else
                  for (final l in advancedHeader) line(l),
              ],
            ],
            if (!(menu.advancedOpen &&
                !isPerfTab &&
                advancedChildren.isNotEmpty))
              SizedBox(height: modal.itemInset),
          ],
          footer: _HintFooter(
            tab: menu.tab,
            hasProfile: profile.isNotEmpty,
            hasGame: hasGame,
            hasOverride: hasOverride,
          ),
        );
      },
    );
    return ModalPresence(child: panel);
  }
}

class _QuickTabBar extends StatelessWidget {
  const _QuickTabBar({required this.tab});

  final QuickMenuTab tab;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    return Padding(
      padding: modal.quickTabsMargin,
      child: Row(
        children: [
          Expanded(
            child: SegmentedChoice<QuickMenuTab>(
              items: QuickMenuTab.values,
              selected: tab,
              height: modal.quickTabHeight,
              labelBuilder: (item) => strings.text(
                item == QuickMenuTab.controls ? 'Controls' : 'Performance',
              ),
              targetBuilder: (item) => TouchItem(TouchArea.choice, item),
            ),
          ),
        ],
      ),
    );
  }
}

/// The button hints: the only part of the panel that follows the selection.
class _HintFooter extends ConsumerWidget {
  const _HintFooter({
    required this.tab,
    required this.hasProfile,
    required this.hasGame,
    required this.hasOverride,
  });

  final QuickMenuTab tab;
  final bool hasProfile;
  final bool hasGame;
  final bool hasOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    if (tab == QuickMenuTab.performance) {
      return ModalHintFooter(
        hints: [
          ControllerHint(button: 'L/R', label: strings.text('Tab')),
          ControllerHint(button: 'B', label: strings.text('Close')),
        ],
      );
    }
    final (:action, :hasHelp) = ref.watch(
      quickMenuStateProvider.select(
        (m) => (
          action: switch (m?.selected) {
            final selected? when selected.isTile => (
              button: 'A',
              label: 'Toggle',
            ),
            QuickRow.cpuBoost || QuickRow.smt => (button: 'A', label: 'Toggle'),
            QuickRow.advanced => (
              button: 'A',
              label: m!.advancedOpen ? 'Collapse' : 'Open',
            ),
            final selected? when selected is QuickPin || selected is QuickRow =>
              (button: ControllerButtonGlyph.leftRight, label: 'Adjust'),
            _ => null,
          },
          hasHelp: m != null && quickRowHelp(m.selected) != null,
        ),
      ),
    );
    return ModalHintFooter(
      hints: [
        ControllerHint(button: 'L/R', label: strings.text('Tab')),
        if (hasHelp) ControllerHint(button: '+', label: strings.text('Help')),
        if (hasProfile)
          ControllerHint(
            button: 'Y',
            label: strings.text(hasGame ? 'Game profile' : 'Default profile'),
          ),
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

/// The upper block growing and shrinking as it folds.
class _Unfold extends StatelessWidget {
  const _Unfold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = context.motion;
    // AnimatedSize relays itself out in place with a zero duration.
    if (!motion.enabled) return child;
    return AnimatedSize(
      duration: motion.medium,
      curve: motion.standard,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}

/// "PREY · GAME PROFILE [Modified]", or "DEFAULT PROFILE" from the home.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.hasGame,
    required this.appTitle,
    required this.hasOverride,
    this.ecoActive = false,
  });

  final bool hasGame;
  final String? appTitle;
  final bool hasOverride;
  final bool ecoActive;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final title = hasGame
        ? '${appTitle ?? ''} · ${strings.text('Game profile')}'
        : strings.text('Default profile');
    return Row(
      children: [
        Expanded(
          child: Text(
            title.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.sectionLabel,
          ),
        ),
        if (ecoActive) StatusChip(label: strings.text('Battery eco')),
        if (ecoActive && hasOverride) SizedBox(width: modal.sliderGap),
        if (hasOverride) StatusChip(label: strings.text('Modified')),
      ],
    );
  }
}
