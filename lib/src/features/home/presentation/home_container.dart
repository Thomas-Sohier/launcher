// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/home/presentation/home_screen.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/dock.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/home_footer.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_grid.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/features/options/presentation/options_menu.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/presentation/pause_overlay.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';

/// Home route; navigation subscriptions stay in the changing subtree.
class HomeContainer extends ConsumerWidget {
  const HomeContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // While an overlay is up, the pause surface composes the Power menu itself
    // (it swaps whole surfaces when the native Guide window takes over), so the
    // home view must not stack a second copy underneath.
    final overlayVisible = ref.watch(
      overlayProvider.select((choice) => choice != null),
    );
    return Scaffold(
      backgroundColor: ref.watch(themeProvider).background,
      body: Stack(
        children: [
          const _HomeContent(),
          const Positioned.fill(child: PauseOverlay()),
          // Modals over the home surface: the dock's Power menu and the tile
          // Options. The pause surface draws them itself while it is up.
          if (!overlayVisible) ...[
            const Positioned.fill(child: PowerMenu()),
            const Positioned.fill(child: OptionsMenu()),
          ],
        ],
      ),
    );
  }
}

class _HomeContent extends ConsumerWidget {
  const _HomeContent();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final dock = ref.watch(focusProvider.select((s) => s.dock));
    final strings = ref.watch(stringsProvider);
    final retained = ref.watch(retainedSessionProvider) != null;
    return HomeScreen(
      settings: ref.watch(homeSettingsProvider),
      theme: theme,
      selectedFolder: ref.watch(focusProvider.select((s) => s.currentFolder)),
      assetsRoot: ref.watch(assetsRootProvider),
      strings: strings,
      tilesBuilder: (metrics) => _FocusedTiles(metrics: metrics),
      dockBuilder: (metrics) => Dock(
        actions: dock,
        theme: theme,
        metrics: metrics,
        strings: strings,
        focusable: !retained,
      ),
      footerBuilder: (metrics) => _HomeFooterHost(metrics: metrics),
    );
  }
}

class _HomeFooterHost extends ConsumerWidget {
  const _HomeFooterHost({required this.metrics});
  final ResponsiveMetrics metrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final focused = ref.watch(
      focusProvider.select(
        (s) => s.region == FocusRegion.dock
            ? 'OK'
            : s.selectedNode is CatalogFolder
            ? 'Open'
            : 'Start',
      ),
    );
    // A retained session takes A over: it resumes instead of launching.
    final session = ref.watch(retainedSessionProvider);
    final confirm = session == null
        ? focused
        : session.launchSpec.profile == AppProfile.realtime
        ? 'Return to stream'
        : 'Resume';
    return HomeFooter(
      theme: ref.watch(themeProvider),
      metrics: metrics,
      strings: strings,
      confirmLabel: strings.text(confirm),
      sectionName: ref.watch(focusProvider.select((s) => _sectionLabel(s))),
      canSwitchSection: ref.watch(
        focusProvider.select((s) => s.sections.length > 1),
      ),
      canGoBack: ref.watch(
        focusProvider.select((s) => s.folderPath.isNotEmpty),
      ),
    );
  }
}

class _FocusedTiles extends ConsumerStatefulWidget {
  const _FocusedTiles({required this.metrics});
  final ResponsiveMetrics metrics;

  @override
  ConsumerState<_FocusedTiles> createState() => _FocusedTilesState();
}

class _FocusedTilesState extends ConsumerState<_FocusedTiles> {
  @override
  Widget build(BuildContext context) {
    final folderOpen = ref.watch(focusProvider.select((s) => s.isFolderOpen));
    final entries = ref.watch(focusProvider.select((s) => s.currentEntries));
    final session = ref.watch(retainedSessionProvider);
    final selection = (
      selectedIndex: ref.watch(selectedTileIndexProvider),
      focused: ref.watch(isTilesFocusedProvider),
      favorites: ref.watch(favoriteEntryIdsProvider),
      theme: ref.watch(themeProvider),
      assetsRoot: ref.watch(assetsRootProvider),
      strings: ref.watch(stringsProvider),
    );
    _publishTilesPerRow();
    // A retained session leads the row, like the suspended game on the
    // console, and holds the cursor: A resumes it, X opens its Options. The
    // focus state underneath is untouched, so the cursor is back where it was
    // once the session resumes or closes.
    final tiles = session == null
        ? entries
        : [session, ...entries.where((node) => node.id != session.id)];
    final selectedIndex = session == null ? selection.selectedIndex : 0;
    final focused = session != null || selection.focused;
    if (!folderOpen) {
      return TileRow(
        entries: tiles,
        selectedIndex: selectedIndex,
        focused: focused,
        metrics: widget.metrics,
        theme: selection.theme,
        assetsRoot: selection.assetsRoot,
        strings: selection.strings,
        favorites: selection.favorites,
        sessionId: session?.id,
      );
    }
    return TileGrid(
      entries: tiles,
      selectedIndex: selectedIndex,
      focused: focused,
      metrics: widget.metrics,
      theme: selection.theme,
      assetsRoot: selection.assetsRoot,
      strings: selection.strings,
      favorites: selection.favorites,
      sessionId: session?.id,
    );
  }

  /// The cursor moves by whole rows inside a folder, so the focus notifier
  /// needs the row length; the layout is the only place that knows it. The
  /// write happens after the frame so the build stays side-effect free.
  void _publishTilesPerRow() {
    final columns = widget.metrics.gridColumns;
    if (ref.read(focusProvider).tilesPerRow == columns) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(focusProvider.notifier).setTilesPerRow(columns);
    });
  }
}

/// Section label shown in the footer: the open folder adds a breadcrumb
/// (`Accueil › PC local`) so the depth is visible without a second header.
String? _sectionLabel(FocusState focus) {
  final breadcrumb = focus.breadcrumb;
  return breadcrumb.isEmpty
      ? focus.currentSection?.name
      : breadcrumb.join(' › ');
}
