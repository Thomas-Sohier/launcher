// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/health_page.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/log_viewer_page.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/games/presentation/file_panel_view.dart';
import 'package:switch_launcher/src/features/profile/presentation/activity_stats_page.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/application_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/connection_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/controllers_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/game_config_view.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/power_display_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_row_tile.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/features/settings/presentation/system_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/wifi_network_page.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// The page frozen in one state, for previews.
typedef SettingsPreview = ({
  SettingsNavState nav,
  SettingsView view,
  Settings settings,
  FilePanel? browser,
  List<ConnectionEntry>? connections,
  WifiPage? wifiPage,
  List<InstalledApplication>? installed,
});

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
            final sidebarWidth = SettingsStyle.sidebarWidthFor(
              constraints.maxWidth,
            );
            return ColoredBox(
              color: style.colors.background,
              child: SafeArea(
                child: Column(
                  children: [
                    _SettingsTopBar(
                      title: context.launcher.strings.text('System Settings'),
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
                            child: _SettingsContentHost(preview: preview),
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
                entry: entry,
              ),
              AddApplicationSubPage() => AddApplicationList(
                fixedNav: fixed,
                fixedInstalled: preview?.installed,
              ),
              GameFoldersSubPage() => GameFoldersList(
                fixedNav: fixed,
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
              GameConfigSubPage() => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      left: context.style.settings.contentPadding.left,
                      right: context.style.settings.contentPadding.right,
                      top: context.style.settings.contentPadding.top,
                    ),
                    child: ConsoleCategoryHeading(
                      icon: kSettingsSchema[category].icon,
                      title: context.launcher.strings.text(
                        kSettingsSchema[category].title,
                      ),
                      subtitle: settingsCategorySubtitle(
                        kSettingsSchema[category].title,
                      ),
                    ),
                  ),
                  Expanded(
                    child: GameConfigView(
                      games: [
                        for (final app in structure.applications)
                          GameConfigScopeEntry(id: app.id, label: app.title),
                      ],
                    ),
                  ),
                ],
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
              null when kSettingsSchema[category].embedsGameConfig => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      left: context.style.settings.contentPadding.left,
                      right: context.style.settings.contentPadding.right,
                      top: context.style.settings.contentPadding.top,
                    ),
                    child: ConsoleCategoryHeading(
                      icon: kSettingsSchema[category].icon,
                      title: context.launcher.strings.text(
                        kSettingsSchema[category].title,
                      ),
                      subtitle: settingsCategorySubtitle(
                        kSettingsSchema[category].title,
                      ),
                    ),
                  ),
                  Expanded(
                    child: GameConfigView(
                      games: [
                        for (final app in structure.applications)
                          GameConfigScopeEntry(id: app.id, label: app.title),
                      ],
                    ),
                  ),
                ],
              ),
              null when kSettingsSchema[category].listsApplications =>
                ApplicationsList(
                  fixedNav: fixed,
                  category: kSettingsSchema[category],
                  applications: structure.applications,
                  favoriteEntries: settings.home.favoriteEntries,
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

class _SettingsHintHost extends ConsumerWidget {
  const _SettingsHintHost({required this.preview});

  final SettingsPreview? preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A preview has no ProviderScope, and most often no sub-page either.
    final subPage = preview != null
        ? preview!.nav.subPage
        : ref.watch(settingsNavProvider.select((n) => n.subPage));
    if (subPage is GameConfigSubPage) return const SizedBox.shrink();
    return _SettingsHintBar(
      hints: switch (preview) {
        final preview? => settingsHints(
          preview.nav,
          preview.view.structure,
          preview.settings,
          context.launcher.strings,
          connection: preview.connections?.elementAtOrNull(
            preview.nav.rowIndex ?? 0,
          ),
          wifiPage: preview.wifiPage,
          installed: preview.installed?.elementAtOrNull(
            preview.nav.rowIndex ?? 0,
          ),
        ),
        null => ref.watch(settingsHintsProvider),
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
        category.title == 'System' &&
        ref.watch(hasUpdateAvailableProvider);
    return Touchable(
      target: TouchItem(TouchArea.settingsCategory, index),
      child: SidebarItem(
        title: context.launcher.strings.text(category.title),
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

  bool get _browsable => _parentRow?.browsableSubPage ?? _cat.browsable;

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
    final selectable = selectableRowIndexesIn(
      rows,
      widget.settings,
      widget.structure.capabilities,
      browsable: _browsable,
    );
    if (_rowKeys.length != rows.length) {
      _rowKeys = List.generate(rows.length, (_) => GlobalKey());
    }
    final storageKey = parentRow == null
        ? 'settings-category-${widget.categoryIndex}'
        : 'settings-submenu-${widget.categoryIndex}-${widget.parentRowIndex}';
    return Scrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        // Where the category or sub-menu was scrolled to survives navigation.
        key: PageStorageKey(storageKey),
        controller: _scrollController,
        padding: context.style.settings.contentPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConsoleCategoryHeading(
              icon: cat.icon,
              parent: parentRow == null ? null : strings.text(cat.title),
              title: strings.text(parentRow?.label ?? cat.title),
              subtitle: parentRow == null
                  ? settingsCategorySubtitle(cat.title)
                  : null,
            ),
            if (parentRow == null && cat.title == 'Connections')
              ConnectionsHubSection(
                fixedView: widget.preview?.view,
                fixedSelectedRow: widget.preview?.nav.rowIndex,
              )
            else if (parentRow == null && cat.title == 'Library')
              LibraryHubSection(
                settings: widget.settings,
                rows: rows,
                rowKeys: _rowKeys,
                fixedView: widget.preview?.view,
                fixedSelectedRow: widget.preview?.nav.rowIndex,
              )
            else if (parentRow == null && cat.title == 'Controllers')
              ControllersHubSection(
                settings: widget.settings,
                rows: rows,
                rowKeys: _rowKeys,
                capabilities: widget.structure.capabilities,
                fixedView: widget.preview?.view,
                fixedSelectedRow: widget.preview?.nav.rowIndex,
                fixedEditValue: widget.preview?.nav.editValue,
              )
            else if (parentRow == null && cat.title == 'Power & display')
              PowerDisplayHubSection(
                settings: widget.settings,
                rows: rows,
                rowKeys: _rowKeys,
                fixedView: widget.preview?.view,
                fixedSelectedRow: widget.preview?.nav.rowIndex,
                fixedEditValue: widget.preview?.nav.editValue,
              )
            else if (parentRow == null && cat.title == 'System')
              SystemHubSection(
                settings: widget.settings,
                rows: rows,
                rowKeys: _rowKeys,
                fixedView: widget.preview?.view,
                fixedSelectedRow: widget.preview?.nav.rowIndex,
                fixedEditValue: widget.preview?.nav.editValue,
              )
            else if (parentRow != null &&
                cat.title == 'System' &&
                parentRow.label == 'System information')
              SystemInfoSubMenuSection(
                settings: widget.settings,
                rows: rows,
                rowKeys: _rowKeys,
                fixedView: widget.preview?.view,
                fixedSelectedRow: widget.preview?.nav.rowIndex,
              )
            else ...[
              if (parentRow == null && cat.title == 'Profile')
                ProfileHeaderCard(
                  userName: widget.settings.user.name,
                  activityStats:
                      widget.preview?.view.activityStats ??
                      ref.read(settingsViewProvider).activityStats,
                  titleCount: widget.structure.applications.length,
                  machineName: widget.preview != null
                      ? widget.preview!.view.system.machine
                      : ref.read(settingsViewProvider).system.machine,
                ),
              if (parentRow == null && cat.title == 'Audio')
                const AudioOutputSection(),
              for (var rowIndex = 0; rowIndex < rows.length; rowIndex++)
                if (isRowVisibleInList(
                      rows,
                      rowIndex,
                      widget.structure.capabilities,
                    ) &&
                    // Profile renders the grouped "Statistiques d'activité"
                    // card below without duplicating the Activity row above it.
                    !(parentRow == null &&
                        cat.title == 'Profile' &&
                        (rows[rowIndex].label == 'Activity' ||
                            rows[rowIndex].label == 'Activity statistics')) &&
                    // Audio output section already renders the "Interface"
                    // heading together with the microphone toggle.
                    !(parentRow == null &&
                        cat.title == 'Audio' &&
                        rows[rowIndex].isSectionHeading) &&
                    // Appearance swatch grid includes its own section heading.
                    !(parentRow == null &&
                        cat.title == 'Appearance' &&
                        rows[rowIndex].isSectionHeading) &&
                    // Home status bar & dock controls are rendered inline below.
                    !(parentRow == null &&
                        cat.title == 'Home' &&
                        (rows[rowIndex].label == 'Screen elements' ||
                            rows[rowIndex].label == 'Status bar' ||
                            rows[rowIndex].label == 'Desktop button')))
                  KeyedSubtree(
                    key: _rowKeys[rowIndex],
                    child: _SettingRowHost(
                      preview: widget.preview,
                      rows: rows,
                      rowIndex: rowIndex,
                      selectable: selectable.contains(rowIndex),
                      structure: widget.structure,
                      settings: widget.settings,
                    ),
                  ),
              if (parentRow == null && cat.title == 'Appearance')
                const AppearanceDisplaySection(),
              if (parentRow == null && cat.title == 'Profile')
                Builder(
                  builder: (_) {
                    final activityIdx = rows.indexWhere(
                      (r) => r.label == 'Activity statistics',
                    );
                    return ProfileSessionSection(
                      activityStats:
                          widget.preview?.view.activityStats ??
                          ref.read(settingsViewProvider).activityStats,
                      activityRowIndex: activityIdx >= 0 ? activityIdx : null,
                      activityRowKey:
                          activityIdx >= 0 && activityIdx < _rowKeys.length
                          ? _rowKeys[activityIdx]
                          : null,
                      fixedSelectedRow: widget.preview?.nav.rowIndex,
                      onOpenActivityStats: widget.preview != null
                          ? null
                          : () => ref
                                .read(settingsNavProvider.notifier)
                                .openActivityStats(),
                    );
                  },
                ),
              if (parentRow == null && cat.title == 'Home')
                HomeStatusBarControlsSection(
                  settings: widget.settings,
                  onUpdateSettings: widget.preview != null
                      ? null
                      : (next) => ref
                            .read(configProvider.notifier)
                            .saveSettings(next),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One row: subscribes only to whether it holds the cursor, to the value being
/// edited when it does, and to the reading it shows, so moving the cursor,
/// adjusting a stepper or a late reading rebuilds the rows concerned and
/// nothing else.
class _SettingRowHost extends ConsumerWidget {
  const _SettingRowHost({
    required this.preview,
    required this.rows,
    required this.rowIndex,
    required this.selectable,
    required this.structure,
    required this.settings,
  });

  final SettingsPreview? preview;
  final List<RowDef> rows;
  final int rowIndex;
  final bool selectable;
  final SettingsStructure structure;
  final Settings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final def = rows[rowIndex];
    final strings = context.launcher.strings;
    if (def.isSectionHeading) {
      return Padding(
        padding: EdgeInsets.only(
          top: context.style.surfaces.consoleSectionGap,
          bottom: context.style.surfaces.consoleRowGap,
        ),
        child: ConsoleSectionLabel(strings.text(def.label)),
      );
    }
    final fixed = preview?.nav;
    final (isSelected, editValue) = fixed != null
        ? (fixed.rowIndex == rowIndex, fixed.editValue)
        : ref.watch(
            settingsNavProvider.select((n) {
              final selected = n.rowIndex == rowIndex;
              return (selected, selected ? n.editValue : null);
            }),
          );
    RowDef? next;
    for (var i = rowIndex + 1; i < rows.length; i++) {
      if (isRowVisibleInList(rows, i, structure.capabilities)) {
        next = rows[i];
        break;
      }
    }
    (String, bool?) read(SettingsView view) => (
      def.value?.call(view, settings, strings) ?? '',
      def.switchState(view, settings),
    );
    // The System information rows report the display the kiosk runs on: only
    // the screen knows its size.
    final screenSize =
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    final (reading, on) = switch (preview) {
      final preview? => read(preview.view),
      null => ref.watch(
        settingsViewProvider.select((v) => read(v.withScreenSize(screenSize))),
      ),
    };
    final effectiveSettings =
        preview == null && def.label == 'Virtual controller'
        ? settings.copyWith(
            targetGamepad: ref.watch(globalTargetGamepadProvider),
          )
        : settings;
    final tile = SettingRowTile(
      def: def,
      isSelected: isSelected,
      on: on,
      settings: effectiveSettings,
      value: switch (def.editor) {
        final editor? => editor.label(
          effectiveSettings,
          editor.position(effectiveSettings),
          strings,
        ),
        null => reading,
      },
      editValue: isSelected ? editValue : null,
      enabled: def.isEnabled(effectiveSettings),
      showRule: next != null && !next.isSectionHeading,
      onAccentSelected: preview != null
          ? null
          : (color) => ref
                .read(configProvider.notifier)
                .saveSettings(effectiveSettings.copyWith(accent: color)),
      onSliderChanged: preview != null
          ? null
          : (value) {
              if (def.label == 'Interface size') {
                final stepped = (value / 5).round() * 5;
                ref
                    .read(configProvider.notifier)
                    .saveSettings(
                      effectiveSettings.copyWith(
                        uiScale: stepped.clamp(85, 125) / 100,
                      ),
                    );
              } else if (def.label == 'Effect volume') {
                final stepped = (value / 5).round() * 5;
                ref
                    .read(configProvider.notifier)
                    .saveSettings(
                      effectiveSettings.copyWith(
                        sound: effectiveSettings.sound.copyWith(
                          volume: stepped.clamp(5, 100) / 100,
                        ),
                      ),
                    );
              }
            },
      onToggleTap: preview != null || def.toggle == null
          ? null
          : () => ref
                .read(configProvider.notifier)
                .saveSettings(
                  def.toggle!.apply(
                    effectiveSettings,
                    on: !def.toggle!.read(effectiveSettings),
                  ),
                ),
      onStepDelta: preview != null || def.editor == null
          ? null
          : (delta) {
              final editor = def.editor!;
              final current = editor.position(effectiveSettings);
              final nextPos = (current + delta).clamp(
                editor.min(effectiveSettings),
                editor.max(effectiveSettings),
              );
              ref
                  .read(configProvider.notifier)
                  .saveSettings(editor.write(effectiveSettings, nextPos));
            },
      onTileShapeChanged: preview != null
          ? null
          : (ratio) => ref
                .read(configProvider.notifier)
                .saveSettings(
                  effectiveSettings.copyWith(
                    home: effectiveSettings.home.copyWith(
                      tileAspectRatio: ratio,
                    ),
                  ),
                ),
    );
    return selectable
        ? Touchable(
            target: TouchItem(TouchArea.settingsRow, rowIndex),
            child: tile,
          )
        : tile;
  }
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
          decoration: style.surfaces.learningCard,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.gamepad_outlined,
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

class _SettingsTopBar extends StatelessWidget {
  const _SettingsTopBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return Container(
      height: style.settings.headerHeight * .56,
      padding: EdgeInsets.symmetric(
        horizontal: style.settings.headerHorizontalPadding * .5,
      ),
      decoration: surfaces.headerBar,
      child: Row(
        children: [
          Icon(
            Icons.settings_outlined,
            size: surfaces.consoleIconSize,
            color: colors.accent,
          ),
          SizedBox(width: surfaces.consoleInlineGap),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleTopBarTitle,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsHintBar extends StatelessWidget {
  const _SettingsHintBar({required this.hints});

  final List<SettingsHint> hints;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final gap = SizedBox(width: style.settings.footerHintGap * .75);
    return Container(
      height: style.settings.footerHeight * .56,
      padding: EdgeInsets.symmetric(
        horizontal: style.settings.footerHorizontalPadding * .5,
      ),
      decoration: surfaces.footerBar,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          for (final (index, hint) in hints.indexed) ...[
            if (index > 0) gap,
            _ConsoleHintItem(button: hint.button, label: hint.label),
          ],
        ],
      ),
    );
  }
}

class _ConsoleHintItem extends StatelessWidget {
  const _ConsoleHintItem({required this.button, required this.label});

  final String button;
  final String label;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final item = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConsoleGlyph(label: button),
        SizedBox(width: style.surfaces.consoleSmallGap * 1.5),
        ContentSwitcher(
          value: label,
          direction: 0,
          from: .25,
          child: Text(label, style: style.text.consoleRowDescription),
        ),
      ],
    );
    final key = navKeyForHint(button);
    if (key == null) return item;
    return Touchable(target: TouchKey(key), child: item);
  }
}
