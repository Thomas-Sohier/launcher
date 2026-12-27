// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/health_page.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/log_viewer_page.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_hints.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_view.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/presentation/file_panel_view.dart';
import 'package:switch_launcher/src/features/profile/presentation/activity_stats_page.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/application_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/connection_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/connections_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/controllers_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/features/settings/presentation/system_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/wifi_network_page.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

export 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, this.preview});

  /// Null: each region subscribes to what it shows, and the page itself to
  /// nothing.
  final SettingsPreview? preview;

  @override
  Widget build(BuildContext context) => LauncherStyleScope.settings(
    child: Builder(
      builder: (context) {
        final style = context.style;
        return LayoutBuilder(
          builder: (context, constraints) {
            final sidebarWidth = style.settings.sidebarWidth;
            return ColoredBox(
              color: style.colors.background,
              child: SafeArea(
                child: Column(
                  children: [
                    SettingsTopBar(
                      title: context.launcher.strings.text('System Settings'),
                      fixedStatus: preview?.status,
                    ),
                    Expanded(
                      // Stretched: the content pane fills the height and its
                      // rows start at the top, however few they are.
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: sidebarWidth,
                            child: _SettingsSidebar(
                              fixedNav: preview?.nav,
                              fixedStructure: preview?.view.structure,
                            ),
                          ),
                          Container(
                            width: style.settings.hairline,
                            color: style.colors.divider,
                          ),
                          Expanded(
                            child: ColoredBox(
                              color: style.settings.detailPane,
                              child: _SettingsContentHost(preview: preview),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _SettingsHintHost(preview: preview),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

class _SettingsContentHost extends ConsumerWidget {
  const _SettingsContentHost({required this.preview});

  final SettingsPreview? preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = this.preview;
    final fixed = preview?.nav;
    final (category, learning, subPage) = fixed != null
        ? (fixed.categoryIndex, fixed.activity is LearningButton, fixed.subPage)
        : ref.watch(
            settingsNavProvider.select(
              (n) => (n.categoryIndex, n.activity is LearningButton, n.subPage),
            ),
          );
    final panel = preview == null
        ? ref.watch(filePanelProvider)
        : preview.browser;
    final Settings settings = preview?.settings ?? ref.watch(settingsProvider);
    // The readings (machine, address, games found) belong to their rows.
    final SettingsStructure structure =
        preview?.view.structure ??
        ref.watch(settingsViewProvider.select((v) => v.structure));
    final entry = switch (subPage) {
      ApplicationSubPage(:final id) =>
        structure.applications.where((e) => e.id == id).firstOrNull,
      _ => null,
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        // A category comes in from its side of the sidebar, a sub-page from
        // the right, and the page it was opened from back from the left.
        ContentSwitcher(
          value: category,
          child: ContentSwitcher(
            value: switch (subPage) {
              null => 0,
              WifiNetworkSubPage() => 2,
              _ => 1,
            },
            axis: Axis.horizontal,
            child: switch (subPage) {
              // Gone from the configuration: the navigation is on its way back.
              ApplicationSubPage() when entry == null =>
                const SizedBox.shrink(),
              ApplicationSubPage() => ApplicationPage(
                key: ValueKey(entry!.id),
                fixedNav: fixed,
                fixedPlayTimes: preview?.playTimes,
                entry: entry,
                settings: settings,
              ),
              AddApplicationSubPage() => AddApplicationList(
                fixedNav: fixed,
                fixedInstalled: preview?.installed,
              ),
              GameFoldersSubPage() => GameFoldersList(
                fixedNav: fixed,
                fixedSummary: preview?.library,
                folders: settings.sources.gameFolders,
              ),
              ConnectionsSubPage(:final list) => ConnectionsList(
                fixedNav: fixed,
                fixedEntries: preview?.connections,
                list: list,
              ),
              WifiNetworkSubPage(:final ssid) => WifiNetworkPage(
                fixedNav: fixed,
                fixedPage: preview?.wifiPage,
                ssid: ssid,
              ),
              GameConfigSubPage() => _GameConfigPane(
                category: kSettingsSchema.firstWhere((c) => c.embedsGameConfig),
                fixedNav: fixed,
              ),
              ActivityStatsSubPage() => ActivityStatsPage(
                parentTitle: context.launcher.strings.text(
                  kSettingsSchema[category].title,
                ),
                selectedIndex:
                    fixed?.rowIndex ??
                    ref.watch(settingsNavProvider.select((n) => n.rowIndex)),
                fixedStats: preview?.view.activityStats,
              ),
              LogViewerSubPage() => LogViewerPage(
                parentTitle: context.launcher.strings.text(
                  kSettingsSchema[category].title,
                ),
              ),
              HealthSubPage() => HealthPage(
                fixedItems: preview?.health,
                parentTitle: context.launcher.strings.text(
                  kSettingsSchema[category].title,
                ),
                selectedIndex:
                    fixed?.rowIndex ??
                    ref.watch(settingsNavProvider.select((n) => n.rowIndex)),
              ),
              SubMenuSubPage(:final returnRow) => _SettingsContentPane(
                preview: preview,
                categoryIndex: category,
                parentRowIndex: returnRow,
                structure: structure,
                settings: settings,
              ),
              null when kSettingsSchema[category].embedsGameConfig =>
                _GameConfigPane(
                  category: kSettingsSchema[category],
                  fixedNav: fixed,
                ),
              null when kSettingsSchema[category].listsApplications =>
                ApplicationsList(
                  fixedNav: fixed,
                  category: kSettingsSchema[category],
                  applications: structure.applications,
                  home: settings.home,
                  fixedPlayTimes: preview?.playTimes,
                ),
              null => _SettingsContentPane(
                preview: preview,
                categoryIndex: category,
                structure: structure,
                settings: settings,
              ),
            },
          ),
        ),
        if (learning) const _LearningOverlay(),
        if (panel != null) FilePanelView(panel: panel),
      ],
    );
  }
}

class _GameConfigPane extends ConsumerWidget {
  const _GameConfigPane({required this.category, required this.fixedNav});

  final CatDef category;

  /// Navigation frozen for previews; null follows [settingsNavProvider].
  final SettingsNavState? fixedNav;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GameConfigEmbeddedView(
    active:
        fixedNav?.onContent ??
        ref.watch(settingsNavProvider.select((n) => n.onContent)),
    heading: SettingsCategoryHeading(category.id),
  );
}

class _SettingsHintHost extends ConsumerWidget {
  const _SettingsHintHost({required this.preview});

  final SettingsPreview? preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsFooterBar(
      hints: switch (preview) {
        SettingsPreview(browser: _?) => ValueList(const []),
        final preview? when !onGameConfig(preview.nav) => settingsHints(
          preview.nav,
          preview.view.structure,
          preview.settings,
          context.launcher.strings,
          connection: switch (preview.nav.row?.slot) {
            final slot? => ConnectionsHub.of(
              preview.view.wifi,
              preview.view.bluetooth,
            )[slot],
            null => preview.connections?.elementAtOrNull(
              preview.nav.rowIndex ?? 0,
            ),
          },
          wifiPage: preview.wifiPage,
          installed: preview.installed?.elementAtOrNull(
            preview.nav.rowIndex ?? 0,
          ),
          unavailable: preview.nav.row?.unavailable?.call(preview.view) != null,
        ),
        null => ref.watch(settingsHintsProvider),
        // Its cursor lives in its own providers, even in a preview.
        _ => ref.watch(gameConfigHintsProvider),
      },
    );
  }
}

/// The categories may not all fit (large interface on a small screen): the
/// open one is kept in view.
class _SettingsSidebar extends ConsumerStatefulWidget {
  const _SettingsSidebar({
    required this.fixedNav,
    required this.fixedStructure,
  });

  /// Navigation frozen for previews; null follows [settingsNavProvider].
  final SettingsNavState? fixedNav;

  /// Structure frozen for previews; null follows [settingsViewProvider].
  final SettingsStructure? fixedStructure;

  @override
  ConsumerState<_SettingsSidebar> createState() => _SettingsSidebarState();
}

class _SettingsSidebarState extends ConsumerState<_SettingsSidebar> {
  final _keys = [for (final _ in kSettingsSchema) GlobalKey()];

  @override
  void initState() {
    super.initState();
    final fixed = widget.fixedNav;
    _reveal(
      fixed?.categoryIndex ?? ref.read(settingsNavProvider).categoryIndex,
    );
    // The list does not rebuild when another category opens (each entry
    // does), so the scroll follows through a listener.
    if (fixed == null) {
      ref.listenManual(
        settingsNavProvider.select((n) => n.categoryIndex),
        (_, category) => _reveal(category),
      );
    }
  }

  @override
  void didUpdateWidget(covariant _SettingsSidebar old) {
    super.didUpdateWidget(old);
    final category = widget.fixedNav?.categoryIndex;
    if (category != null && category != old.fixedNav?.categoryIndex) {
      _reveal(category);
    }
  }

  void _reveal(int category) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _keys[category].currentContext;
      if (target == null) return;
      final position = Scrollable.of(target).position;
      final box = target.findRenderObject()!;
      // Only as far as needed: nothing moves while everything fits.
      position.ensureVisible(
        box,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
      position.ensureVisible(
        box,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final strings = context.launcher.strings;
    final SettingsStructure structure =
        widget.fixedStructure ??
        ref.watch(settingsViewProvider.select((v) => v.structure));
    final items = <Widget>[];
    String? lastZone;
    for (var i = 0; i < kSettingsSchema.length; i++) {
      final category = kSettingsSchema[i];
      if (!category.isShown(structure.capabilities)) {
        continue;
      }
      if (category.zone != lastZone) {
        items.add(
          SidebarSectionHeading(
            label: strings.text(category.zone),
            first: lastZone == null,
          ),
        );
        lastZone = category.zone;
      }
      items.add(
        KeyedSubtree(
          key: _keys[i],
          child: _SidebarCategory(fixedNav: widget.fixedNav, index: i),
        ),
      );
    }
    return ColoredBox(
      color: style.colors.chrome,
      child: SingleChildScrollView(
        padding: style.settings.sidebarPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: items,
        ),
      ),
    );
  }
}

/// One category: subscribes only to whether it is the open one, so changing
/// category rebuilds the two concerned.
class _SidebarCategory extends ConsumerWidget {
  const _SidebarCategory({required this.fixedNav, required this.index});

  final SettingsNavState? fixedNav;
  final int index;

  (bool, bool) _state(SettingsNavState nav) {
    final current = nav.categoryIndex == index;
    return (current, current && nav.onContent);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = fixedNav;
    final (current, dimmed) = fixed != null
        ? _state(fixed)
        : ref.watch(settingsNavProvider.select(_state));
    final category = kSettingsSchema[index];
    final hasBadge =
        fixed == null &&
        category.id == SettingsCategoryId.system &&
        ref.watch(hasUpdateAvailableProvider);
    return Touchable(
      target: TouchItem(TouchArea.settingsCategory, index),
      child: SidebarItem(
        title: context.launcher.strings.text(category.label),
        icon: category.icon,
        isCurrent: current,
        dimmed: dimmed,
        hasBadge: hasBadge,
      ),
    );
  }
}

class _SettingsContentPane extends ConsumerStatefulWidget {
  const _SettingsContentPane({
    required this.preview,
    required this.categoryIndex,
    this.parentRowIndex,
    required this.structure,
    required this.settings,
  });

  /// Page frozen for previews; null follows the providers.
  final SettingsPreview? preview;
  final int categoryIndex;

  /// Non-null when rendering a declarative sub-menu owned by this row of the
  /// category.
  final int? parentRowIndex;
  final SettingsStructure structure;
  final Settings settings;

  @override
  ConsumerState<_SettingsContentPane> createState() =>
      _SettingsContentPaneState();
}

class _SettingsContentPaneState extends ConsumerState<_SettingsContentPane> {
  final ScrollController _scrollController = ScrollController();

  CatDef get _cat => kSettingsSchema[widget.categoryIndex];

  RowDef? get _parentRow => switch (widget.parentRowIndex) {
    final index? => _cat.rows.elementAtOrNull(index),
    null => null,
  };

  List<RowDef> get _rows => _parentRow?.subRows ?? _cat.rows;

  bool get _browsable => _parentRow?.browsableSubPage ?? false;

  SettingsNavState get _nav =>
      widget.preview?.nav ?? ref.read(settingsNavProvider);

  @override
  void initState() {
    super.initState();
    // Opened on a low row: start there instead of off screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _nav.onContent) {
        _scrollToRow(animate: false);
      }
    });
    // The pane does not rebuild when the cursor moves between rows (each row
    // host does), so the scroll follows the cursor through a listener.
    if (widget.preview == null) {
      ref.listenManual(
        settingsNavProvider.select(
          (n) => (n.rowIndex, n.categoryIndex, n.subPage),
        ),
        (previous, next) {
          if (next.$1 != null && next != previous) _scrollAfterFrame();
        },
      );
    }
  }

  void _scrollAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToRow(animate: true);
    });
  }

  /// One key per row of the open pane, to bring the focused one into view.
  List<GlobalKey> _rowKeys = const [];

  /// Scrolls to the focused row; the first one goes back to the top so the
  /// category heading stays visible.
  void _scrollToRow({required bool animate}) {
    if (!_scrollController.hasClients) return;
    final nav = _nav;
    final rowIndex = nav.rowIndex;
    if (rowIndex == null) return;
    final selectable = selectableRowIndexesIn(
      _rows,
      widget.settings,
      widget.structure.capabilities,
      browsable: _browsable,
    );
    // Without animation: opened there, not scrolled there.
    final motion = animate
        ? context.motion
        : const LauncherMotion(enabled: false);
    if (selectable.isEmpty || rowIndex == selectable.first) {
      _scrollController.scrollTo(0, motion: motion);
      return;
    }
    final target = rowIndex < _rowKeys.length
        ? _rowKeys[rowIndex].currentContext
        : null;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: .35,
      duration: motion.medium,
      curve: motion.standard,
    );
  }

  double? _contentExtent;

  /// The page changed height: something above the cursor was read after it
  /// opened (the health of the services) and may have pushed its row away.
  bool _onMetrics(ScrollMetricsNotification notification) {
    final extent = notification.metrics.maxScrollExtent;
    if (extent == _contentExtent) return false;
    _contentExtent = extent;
    final row = _nav.rowIndex;
    final target = row != null && row < _rowKeys.length
        ? _rowKeys[row].currentContext?.findRenderObject()
        : null;
    if (widget.preview != null || target == null || !target.attached) {
      return false;
    }
    final viewport = RenderAbstractViewport.of(target);
    final offset = notification.metrics.pixels;
    final hidden =
        viewport.getOffsetToReveal(target, 0).offset < offset ||
        viewport.getOffsetToReveal(target, 1).offset > offset;
    if (hidden) _scrollToRow(animate: false);
    return false;
  }

  @override
  void didUpdateWidget(covariant _SettingsContentPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nav = widget.preview?.nav;
    final old = oldWidget.preview?.nav;
    if (nav != null &&
        old != null &&
        nav.onContent &&
        (nav.rowIndex != old.rowIndex ||
            nav.categoryIndex != old.categoryIndex ||
            nav.subPage != old.subPage)) {
      _scrollAfterFrame();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cat = _cat;
    final parentRow = _parentRow;
    final rows = _rows;
    final strings = context.launcher.strings;
    if (_rowKeys.length != rows.length) {
      _rowKeys = List.generate(rows.length, (_) => GlobalKey());
    }
    final storageKey = parentRow == null
        ? 'settings-category-${widget.categoryIndex}'
        : 'settings-submenu-${widget.categoryIndex}-${widget.parentRowIndex}';
    return LauncherScrollbar(
      controller: _scrollController,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetrics,
        child: SingleChildScrollView(
          // Where the category or sub-menu was scrolled to survives navigation.
          key: PageStorageKey(storageKey),
          controller: _scrollController,
          padding: context.style.settings.contentPadding,
          child: SettingsRowsScope(
            rows: rows,
            rowKeys: _rowKeys,
            structure: widget.structure,
            settings: widget.settings,
            preview: widget.preview,
            child: SettingsColumn(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConsoleCategoryHeading(
                    icon: cat.icon,
                    parent: parentRow == null ? null : strings.text(cat.label),
                    title: strings.text(parentRow?.label ?? cat.label),
                    subtitle: parentRow == null ? cat.subtitle : null,
                  ),
                  _section(cat, parentRow),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the pane shows under its heading: most categories are plain rows.
Widget _section(CatDef category, RowDef? parentRow) {
  if (parentRow != null) {
    return parentRow.id == SettingsRowId.systemInformation
        ? const SystemInfoSubMenuSection()
        : const SettingsRows();
  }
  return switch (category.id) {
    SettingsCategoryId.profile => const ProfileSection(),
    SettingsCategoryId.library => const LibraryHubSection(),
    SettingsCategoryId.controllers => const ControllersHubSection(),
    SettingsCategoryId.connections => const ConnectionsHubSection(),
    SettingsCategoryId.system => const SystemHubSection(),
    // The last two have their own pane.
    SettingsCategoryId.appearance ||
    SettingsCategoryId.home ||
    SettingsCategoryId.audio ||
    SettingsCategoryId.power ||
    SettingsCategoryId.performance ||
    SettingsCategoryId.applications => const SettingsRows(),
  };
}

class _LearningOverlay extends StatelessWidget {
  const _LearningOverlay();

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final strings = context.launcher.strings;
    return ColoredBox(
      color: style.colors.scrimLearning,
      child: Center(
        child: Container(
          width: settings.learningWidth,
          padding: settings.learningCardPadding,
          decoration: style.surfaces.panel,
          foregroundDecoration: style.surfaces.panelOutline,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.gamepad2,
                color: style.colors.accent,
                size: settings.learningIconSize,
              ),
              SizedBox(height: settings.learningTitleGap),
              Text(
                strings.text('Press a button or combo'),
                textAlign: TextAlign.center,
                style: style.text.dialogTitle,
              ),
              SizedBox(height: settings.learningBodyGap),
              Text(
                strings.text('The next gesture will become your Guide button.'),
                textAlign: TextAlign.center,
                style: style.text.bodyMuted,
              ),
              SizedBox(height: settings.learningHintGap),
              ControllerHint(button: 'B', label: strings.text('Cancel')),
            ],
          ),
        ),
      ),
    );
  }
}
