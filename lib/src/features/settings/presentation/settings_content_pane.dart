// Right-hand scrollable content pane for declarative Settings categories and
// sub-menus.

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/connections_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/controllers_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_hub_section.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/features/settings/presentation/system_hub_section.dart';
import 'package:switch_launcher/src/shared/navigation/focus_scroll_tracker.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class SettingsContentPane extends ConsumerStatefulWidget {
  const SettingsContentPane({
    super.key,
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
  ConsumerState<SettingsContentPane> createState() =>
      _SettingsContentPaneState();
}

class _SettingsContentPaneState extends ConsumerState<SettingsContentPane> {
  final FocusScrollTracker _scroll = FocusScrollTracker();
  double? _contentExtent;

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

  /// Scrolls to the focused row; the first one goes back to the top so the
  /// category heading stays visible.
  void _scrollToRow({required bool animate}) {
    if (!mounted) return;
    final rowIndex = _nav.rowIndex;
    if (rowIndex == null) return;
    final selectable = selectableRowIndexesIn(
      _rows,
      widget.settings,
      widget.structure.capabilities,
      browsable: _browsable,
    );
    _scroll.scrollTo(
      selectable.isEmpty ? 0 : rowIndex,
      context: context,
      animate: animate,
      firstIndex: selectable.isEmpty ? 0 : selectable.first,
    );
  }

  /// The page changed height: something above the cursor was read after it
  /// opened (the health of the services) and may have pushed its row away.
  bool _onMetrics(ScrollMetricsNotification notification) {
    final extent = notification.metrics.maxScrollExtent;
    if (extent == _contentExtent) return false;
    _contentExtent = extent;
    final row = _nav.rowIndex;
    final target = row != null
        ? _scroll.keyOrNull(row)?.currentContext?.findRenderObject()
        : null;
    if (widget.preview != null || target == null || !target.attached) {
      return false;
    }
    final viewport = RenderAbstractViewport.of(target);
    final offset = notification.metrics.pixels;
    final hidden =
        viewport.getOffsetToReveal(target, 0).offset < offset ||
        viewport.getOffsetToReveal(target, 1).offset > offset;
    if (hidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToRow(animate: false);
      });
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant SettingsContentPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.categoryIndex != oldWidget.categoryIndex ||
        widget.parentRowIndex != oldWidget.parentRowIndex) {
      _contentExtent = null;
      _scroll.resetKeys();
    }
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
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cat = _cat;
    final parentRow = _parentRow;
    final rows = _rows;
    final strings = context.launcher.strings;
    final rowKeys = _scroll.keysForCount(rows.length);
    final storageKey = parentRow == null
        ? 'settings-category-${widget.categoryIndex}'
        : 'settings-submenu-${widget.categoryIndex}-${widget.parentRowIndex}';
    return LauncherScrollbar(
      controller: _scroll.controller,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetrics,
        child: SingleChildScrollView(
          // Where the category or sub-menu was scrolled to survives navigation.
          key: PageStorageKey(storageKey),
          controller: _scroll.controller,
          padding: context.style.settings.contentPadding,
          child: SettingsRowsScope(
            rows: rows,
            rowKeys: rowKeys,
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
