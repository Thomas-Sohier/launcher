// Quick menu: one console-style panel on the right edge. Brightness, volume
// and the toggle tiles, then the performance profile of the game (or the
// default one) with its advanced settings folded away. Same language as the
// Guide panel (graphite, shared focus frame, button hints). A row the machine
// cannot offer is not drawn; which rows exist is decided by `quickLines`.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/presentation/system_status_strip.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/game_usage_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_row.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_tiles.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_usage.dart';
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
    pins: ref.watch(quickPinsProvider),
    advancedOpen: advancedOpen,
  );
  return (
    lines: ValueList([for (final line in lines) ValueList(line)]),
    hasGame: perf.hasGame,
    appTitle: perf.appTitle,
    hasOverride: perf.hasOverride,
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
                inProfile: m.selected.inProfile,
                onTile: m.selected.isTile,
                onAdvanced: m.selected == QuickRow.advanced,
              ),
      ),
    );
    if (menu == null) return const ModalPresence(child: null);
    final (:lines, :hasGame, :appTitle, :hasOverride) = ref.watch(
      _structureProvider,
    );
    ref.watch(connectivityFollowerProvider);
    // Only its appearing: each reading rebuilds its own line.
    final usage = ref.watch(gameUsageProvider.select((u) => u != null));
    // Advanced settings and new lines move the rows: reveal the selection.
    final layout = (menu.advancedOpen, lines, usage);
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
        // Advanced settings take the room of the upper block, which folds to
        // one line until the selection comes back to it.
        final folded = menu.advancedOpen && menu.inProfile && top.isNotEmpty;

        return ModalPanel(
          placement: ModalPlacement.right,
          statusStrip: const SystemStatusStrip(),
          panelKey: const ValueKey('quick-panel'),
          header: ModalHeader(
            padding: modal.quickHeaderPadding,
            leading: Icon(
              Icons.tune_rounded,
              color: style.colors.accent,
              size: modal.quickHeaderIconSize,
            ),
            title: strings.text('Quick settings'),
          ),
          body: [
            SizedBox(height: modal.itemInset),
            _Unfold(
              child: folded
                  ? const QuickSummary()
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final l in top) line(l)],
                    ),
            ),
            if (profile.isNotEmpty || menu.loaded) ...[
              SizedBox(height: modal.itemInset),
              const Rule(),
              _SectionHeader(
                hasGame: hasGame,
                appTitle: appTitle,
                hasOverride: hasOverride,
              ),
              const QuickGameUsage(),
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
              for (final l in profile) line(l),
            ],
            SizedBox(height: modal.itemInset),
          ],
          hints: [
            if (profile.isNotEmpty)
              ControllerHint(
                button: 'Y',
                label: strings.text(
                  hasGame ? 'Game profile' : 'Default profile',
                ),
              ),
            if (hasOverride)
              ControllerHint(button: 'X', label: strings.text('Reset')),
            if (menu.onTile)
              ControllerHint(button: 'A', label: strings.text('Toggle')),
            if (menu.onAdvanced)
              ControllerHint(
                button: 'A',
                label: strings.text(menu.advancedOpen ? 'Collapse' : 'Open'),
              ),
            ControllerHint(button: 'B', label: strings.text('Close')),
          ],
        );
      },
    );
    return ModalPresence(child: panel);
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
  });

  final bool hasGame;
  final String? appTitle;
  final bool hasOverride;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final title = hasGame
        ? '${appTitle ?? ''} · ${strings.text('Game profile')}'
        : strings.text('Default profile');
    return Padding(
      padding: modal.sectionPadding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.sectionLabel,
            ),
          ),
          if (hasOverride)
            Container(
              padding: modal.chipPadding,
              decoration: style.surfaces.accentChip,
              child: Text(
                strings.text('Modified'),
                style: style.text.chipLabel.copyWith(
                  color: style.colors.accent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
