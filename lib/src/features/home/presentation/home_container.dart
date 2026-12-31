// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/features/battery/presentation/battery_indicators.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/application/launch_origin_tracker.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/home/presentation/home_screen.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/dock.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/home_footer.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/last_launch_line.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/launch_notice.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/status_bar.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_grid.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/features/network/presentation/network_indicators.dart';
import 'package:switch_launcher/src/features/options/presentation/options_menu.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/presentation/pause_overlay.dart';
import 'package:switch_launcher/src/features/power/presentation/power_confirm_dialog.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_menu.dart';
import 'package:switch_launcher/src/features/session_switch/presentation/session_exit_confirm_dialog.dart';
import 'package:switch_launcher/src/features/session_switch/presentation/session_switch_dialog.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/feedback_providers.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

/// Home route; navigation subscriptions stay in the changing subtree.
class HomeContainer extends ConsumerWidget {
  const HomeContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // While the Guide menu is up, the pause surface composes its own modals
    // (it swaps whole surfaces when the native Guide window takes over), so the
    // home view must not stack a second copy underneath.
    final overlayVisible = ref.watch(
      overlayProvider.select((choice) => choice != null),
    );
    // The native Guide window renders its own modals: mounting them here too
    // would animate a hidden duplicate.
    final nativeGuideVisible = ref.watch(
      launcherViewsProvider.select((view) => view is GuideViewMenu),
    );
    return LauncherRouteScaffold(
      body: Stack(
        children: [
          const _HomeContent(),
          // Above the tiles and under the pause surface: the scrim saying
          // which application is starting while the launcher is frozen.
          const Positioned.fill(child: LaunchNotice()),
          const Positioned.fill(child: PauseOverlay()),
          // Modals over the home surface: the dock's Power menu, the tile
          // Options and the close-session prompt.
          if (!overlayVisible && !nativeGuideVisible) ...[
            const Positioned.fill(child: PowerMenu()),
            const Positioned.fill(child: QuickMenu()),
            const Positioned.fill(child: PowerConfirmDialog()),
            const Positioned.fill(child: OptionsMenu()),
            const Positioned.fill(child: SessionSwitchDialog()),
            const Positioned.fill(child: SessionExitConfirmDialog()),
          ],
        ],
      ),
    );
  }
}

/// Hero backdrop path for the currently focused tile, or `null` when focus is
/// outside the tiles (e.g. on the dock), a custom wallpaper is configured, or
/// the focused entry has no cached hero artwork.
final activeHeroBackdropProvider = Provider<String?>((ref) {
  final hasCustomBg = ref.watch(
    homeLayoutProvider.select(
      (l) => l.background != null && l.background!.isNotEmpty,
    ),
  );
  if (hasCustomBg) return null;
  final focusedTileId = ref.watch(
    focusProvider.select(
      (s) => s.region == FocusRegion.tiles ? s.selectedNode?.id : null,
    ),
  );
  if (focusedTileId == null) return null;
  final hero = ref.watch(
    gameMetadataProvider.select((m) => m.value?[focusedTileId]?.heroPath),
  );
  return hero != null && hero.isNotEmpty ? hero : null;
});

class _HomeContent extends ConsumerWidget {
  const _HomeContent();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dock = ref.watch(focusProvider.select((s) => s.dock));
    final layout = ref.watch(homeLayoutProvider);
    final heroBackdrop = ref.watch(activeHeroBackdropProvider);
    final hasHero = heroBackdrop != null;
    return HomeScreen(
      layout: layout,
      selectedFolder: ref.watch(focusProvider.select((s) => s.currentFolder)),
      heroBackdrop: heroBackdrop,
      tilesBuilder: (metrics) => _FocusedTiles(metrics: metrics),
      dockBuilder: (metrics) =>
          Dock(actions: dock, metrics: metrics, frosted: hasHero),
      bandBuilder: (metrics) => LastLaunchLine(frosted: hasHero),
      footerBuilder: (metrics) =>
          _HomeFooterHost(metrics: metrics, frosted: hasHero),
      statusBuilder: (metrics) => _StatusBarHost(metrics: metrics),
    );
  }
}

class _StatusBarHost extends ConsumerWidget {
  const _StatusBarHost({required this.metrics});
  final ResponsiveMetrics metrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(statusBarPrefsProvider);
    final padding = StatusBar.itemPadding(context);
    final size = context.style.home.statusIconSize;
    final showFilters = ref.watch(
      focusProvider.select((s) => !s.isFolderOpen && s.sections.length > 1),
    );
    return StatusBar(
      prefs: prefs,
      metrics: metrics,
      centerSlot: showFilters ? const _SectionFilterBar() : null,
      // Each item subscribes on its own: a battery tick rebuilds only it, and
      // a hidden item does not keep its poller running.
      tunnelSlot: prefs.showNetwork
          ? ActiveTunnel(
              size: size,
              showName: false,
              quiet: true,
              padding: padding,
            )
          : null,
      networkSlot: prefs.showNetwork
          ? ActiveNetwork(size: size, quiet: true, padding: padding)
          : null,
      bluetoothSlot: prefs.showNetwork
          ? ActiveBluetooth(size: size, quiet: true, padding: padding)
          : null,
      controllerBatteriesSlot: prefs.showControllerBattery
          ? const _ControllerBatteriesSlot()
          : null,
      batterySlot: prefs.showBattery ? const _OwnBatterySlot() : null,
      now: ref.watch(clockProvider),
    );
  }
}

class _SectionFilterBar extends ConsumerWidget {
  const _SectionFilterBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = ref.watch(focusProvider.select((s) => s.sections));
    final activeIndex = ref.watch(focusProvider.select((s) => s.sectionIndex));
    if (sections.length <= 1) return const SizedBox.shrink();
    final home = context.style.home;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, section) in sections.indexed) ...[
          if (index > 0) SizedBox(width: home.statusInnerGap),
          Touchable(
            target: TouchItem(TouchArea.section, index),
            child: Padding(
              padding: home.filterPadding,
              child: DecoratedBox(
                decoration: home.filterButton(active: index == activeIndex),
                child: Text(
                  section.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: home.filterLabel(active: index == activeIndex),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _OwnBatterySlot extends ConsumerWidget {
  const _OwnBatterySlot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(batteryStatusProvider);
    if (status == null) return const SizedBox.shrink();
    return Padding(
      padding: StatusBar.itemPadding(context),
      child: OwnBatteryIndicator(
        status: status,
        size: context.style.home.statusBatterySize,
        quiet: true,
      ),
    );
  }
}

class _ControllerBatteriesSlot extends ConsumerWidget {
  const _ControllerBatteriesSlot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final batteries = ref.watch(visibleControllerBatteriesProvider);
    if (batteries.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: StatusBar.itemPadding(context),
      child: ControllerBatteriesRow(
        batteries: batteries,
        size: context.style.home.statusIconSize,
        quiet: true,
      ),
    );
  }
}

class _HomeFooterHost extends ConsumerWidget {
  const _HomeFooterHost({required this.metrics, this.frosted = false});
  final ResponsiveMetrics metrics;
  final bool frosted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    // On the retained session's tile, A resumes instead of launching.
    final confirm = ref.watch(
      focusProvider.select(
        (s) => s.region == FocusRegion.dock
            ? 'OK'
            : s.selectedNode is CatalogFolder
            ? 'Open'
            : s.session == null || s.selectedNode?.id != s.session?.id
            ? 'Play'
            : 'Resume',
      ),
    );
    // In the "All software" grid, L/R pick its filter, + cycles sort and −
    // opens search.
    final inLibrary = ref.watch(
      focusProvider.select((s) => s.currentFolder is AllSoftwareFolder),
    );
    final filter = ref.watch(
      focusProvider.select(
        (s) => s.currentFolder is AllSoftwareFolder
            ? strings.filterLabel(
                s.libraryFilter.label,
                s.currentEntries.length,
              )
            : null,
      ),
    );
    final sectionName = ref.watch(
      focusProvider.select((s) => _sectionLabel(s, strings)),
    );
    return HomeFooter(
      metrics: metrics,
      frosted: frosted,
      confirmLabel: strings.text(confirm),
      // A hidden battery keeps no poller running either.
      battery:
          ref.watch(
            statusBarPrefsProvider.select((s) => s.showControllerBattery),
          )
          ? ref.watch(
              weakestControllerBatteryProvider.select(
                (b) => b != null && b.isLow && !b.charging ? b : null,
              ),
            )
          : null,
      sectionName: sectionName,
      canSwitchSection:
          !inLibrary &&
          ref.watch(focusProvider.select((s) => s.sections.length > 1)),
      filterLabel: filter,
      showLibraryHints: inLibrary,
      showQuickSearch:
          !inLibrary &&
          ref.watch(focusProvider.select((s) => s.library != null)),
      showTileActions: ref.watch(
        focusProvider.select(
          (s) =>
              s.region == FocusRegion.tiles &&
              s.selectedNode is CatalogApplication,
        ),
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
  /// Depth and section name last shown, to tell which way the new tiles come
  /// from.
  (int, String?)? _shown;
  var _axis = Axis.horizontal;
  var _direction = 0;

  void _follow(int depth, String? section) {
    final shown = _shown;
    _shown = (depth, section);
    if (shown == null || shown == _shown) return;
    if (depth != shown.$1) {
      // Into a folder from below, back out from above.
      _axis = Axis.vertical;
      _direction = depth > shown.$1 ? 1 : -1;
    } else {
      // Sections wrap around: the button says the side, not the index.
      _axis = Axis.horizontal;
      _direction = switch (ref.read(focusFeedbackProvider).lastKey) {
        NavKey.l || NavKey.minus => -1,
        _ => 1,
      };
    }
  }

  @override
  Widget build(BuildContext context) {
    final folderOpen = ref.watch(focusProvider.select((s) => s.isFolderOpen));
    final entries = ref.watch(focusProvider.select((s) => s.currentEntries));
    final sessionId = ref.watch(focusProvider.select((s) => s.session?.id));
    final selection = (
      selectedIndex: ref.watch(selectedTileIndexProvider),
      focused: ref.watch(isTilesFocusedProvider),
      favorites: ref.watch(favoriteEntryIdsProvider),
    );
    final strings = context.launcher.strings;
    // The label, not the duration: a checkpoint that leaves it unchanged
    // rebuilds nothing.
    final selectedId = ref.watch(
      focusProvider.select((s) => s.selectedNode?.id),
    );
    final played = ref.watch(
      playTimeProvider.select(
        (totals) =>
            strings.playSpan(totals.value?[selectedId] ?? Duration.zero),
      ),
    );
    _publishTilesPerRow();
    // What replaces the whole set of tiles: a folder, a section, a filter,
    // a sort order or a search query. Keyed by section name rather than index
    // so pinning/unpinning the first favourite (which inserts/removes the
    // Favorites row ahead of All and shifts sectionIndex) does not tear down
    // TileRow or replay ContentSwitcher.
    final view = ref.watch(
      focusProvider.select(
        (s) => (
          s.folderPath.join('/'),
          s.currentSection?.name,
          s.libraryFilter,
          s.librarySort,
          s.libraryQuery,
        ),
      ),
    );
    final metadata = selectedId == null
        ? null
        : ref.watch(gameMetadataProvider.select((m) => m.value?[selectedId]));
    final depth = ref.read(focusProvider).folderPath.length;
    _follow(depth, view.$2);
    return ContentSwitcher(
      value: view,
      axis: _axis,
      direction: _direction,
      // A new view starts its scroll where it is, without a glide.
      child: KeyedSubtree(
        key: ValueKey((view.$1, view.$2)),
        child: _tiles(
          folderOpen,
          entries,
          selection,
          sessionId,
          played: played,
          metadata: metadata,
          emptyMessage: view.$5.isNotEmpty
              ? strings.text('No matching applications')
              : null,
        ),
      ),
    );
  }

  Widget _tiles(
    bool folderOpen,
    List<CatalogNode> entries,
    ({int selectedIndex, bool focused, Set<String> favorites}) selection,
    String? sessionId, {
    String? played,
    GameMetadata? metadata,
    String? emptyMessage,
  }) {
    final tracker = ref.read(launchOriginTrackerProvider);
    if (!folderOpen) {
      return TileRow(
        entries: entries,
        selectedIndex: selection.selectedIndex,
        focused: selection.focused,
        metrics: widget.metrics,
        favorites: selection.favorites,
        sessionId: sessionId,
        played: played,
        metadata: metadata,
        originTracker: tracker,
      );
    }
    return TileGrid(
      entries: entries,
      selectedIndex: selection.selectedIndex,
      focused: selection.focused,
      metrics: widget.metrics,
      favorites: selection.favorites,
      sessionId: sessionId,
      originTracker: tracker,
      emptyMessage: emptyMessage,
      played: played,
      metadata: metadata,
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
/// Inside "All software", a non-default sort and an active search query follow
/// discreetly on the same line.
String? _sectionLabel(FocusState focus, AppStrings strings) {
  final breadcrumb = focus.breadcrumb;
  final base = breadcrumb.isEmpty
      ? focus.currentSection?.name
      : breadcrumb.join(' › ');
  if (focus.currentFolder is! AllSoftwareFolder || base == null) return base;
  return [
    base,
    if (focus.librarySort != LibrarySort.defaultOrder)
      strings.text(focus.librarySort.label),
    if (focus.libraryQuery.isNotEmpty) strings.quoted(focus.libraryQuery),
  ].join(' · ');
}
