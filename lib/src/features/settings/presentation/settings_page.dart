// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/games/presentation/file_panel_view.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_row_tile.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/theme/settings_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/page_header_bar.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    this.nav,
    required this.view,
    required this.settings,
    this.gameFolders,
  });

  /// Null means that changing navigation is subscribed to by each region.
  final SettingsNavState? nav;

  /// Game-folders panel shown with a fixed [nav] (previews); otherwise the
  /// content pane subscribes to it.
  final FilePanel? gameFolders;
  final SettingsView view;
  final Settings settings;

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
                    const PageHeaderBar(
                      icon: Icons.settings_outlined,
                      title: 'System Settings',
                    ),
                    Expanded(
                      // Stretched: the content pane fills the height and its
                      // rows start at the top, however few they are.
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: sidebarWidth,
                            child: _SettingsSidebarHost(nav: nav),
                          ),
                          Container(
                            width: style.settings.hairline,
                            color: style.colors.divider,
                          ),
                          Expanded(
                            child: _SettingsContentHost(
                              nav: nav,
                              gameFolders: gameFolders,
                              view: view,
                              settings: settings,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _SettingsHintHost(nav: nav, settings: settings),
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

class _SettingsSidebarHost extends ConsumerWidget {
  const _SettingsSidebarHost({required this.nav});
  final SettingsNavState? nav;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = nav;
    final (category, onContent) = fixed != null
        ? (fixed.categoryIndex, fixed.onContent)
        : ref.watch(
            settingsNavProvider.select((n) => (n.categoryIndex, n.onContent)),
          );
    return _SettingsSidebar(selectedCategory: category, onContent: onContent);
  }
}

class _SettingsContentHost extends ConsumerWidget {
  const _SettingsContentHost({
    required this.nav,
    required this.gameFolders,
    required this.view,
    required this.settings,
  });
  final SettingsNavState? nav;
  final FilePanel? gameFolders;
  final SettingsView view;
  final Settings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = nav;
    final (category, learning) = fixed != null
        ? (fixed.categoryIndex, fixed.learning)
        : ref.watch(
            settingsNavProvider.select((n) => (n.categoryIndex, n.learning)),
          );
    return _SettingsContentPane(
      fixedNav: fixed,
      categoryIndex: category,
      learning: learning,
      gameFolders: fixed == null ? ref.watch(filePanelProvider) : gameFolders,
      view: view,
      settings: fixed == null ? ref.watch(settingsProvider) : settings,
    );
  }
}

class _SettingsHintHost extends ConsumerWidget {
  const _SettingsHintHost({required this.nav, required this.settings});
  final SettingsNavState? nav;
  final Settings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = nav;
    if (fixed != null) return _SettingsHintBar(nav: fixed, settings: settings);
    final (onContent, editing, category, row) = ref.watch(
      settingsNavProvider.select(
        (n) => (n.onContent, n.editing, n.categoryIndex, n.rowIndex),
      ),
    );
    return _SettingsHintBar(
      // The hint bar reads whether a value is being edited, never its value.
      nav: SettingsNavState(
        categoryIndex: category,
        rowIndex: row,
        onContent: onContent,
        editValue: editing ? 0 : null,
      ),
      settings: ref.watch(settingsProvider),
    );
  }
}

class _SettingsSidebar extends StatelessWidget {
  const _SettingsSidebar({
    required this.selectedCategory,
    required this.onContent,
  });
  final int selectedCategory;
  final bool onContent;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return ColoredBox(
      color: style.colors.background,
      child: ListView.builder(
        padding: style.settings.sidebarPadding,
        itemCount: kSettingsSchema.length,
        itemBuilder: (context, i) {
          final cat = kSettingsSchema[i];
          return Touchable(
            target: TouchItem(TouchArea.settingsCategory, i),
            child: _SidebarItem(
              title: cat.title,
              icon: cat.icon,
              isCurrent: i == selectedCategory,
              dimmed: i == selectedCategory && onContent,
            ),
          );
        },
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.title,
    required this.icon,
    required this.isCurrent,
    required this.dimmed,
  });
  final String title;
  final IconData icon;
  final bool isCurrent;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final colors = style.colors;
    final focused = isCurrent && !dimmed;
    return Padding(
      padding: settings.sidebarItemMargin,
      child: FocusFrame(
        active: focused,
        radius: style.radii.row,
        child: AnimatedContainer(
          duration: settings.sidebarAnimation,
          height: settings.sidebarItemHeight,
          padding: settings.sidebarItemPadding,
          decoration: style.surfaces.listRow(focused: focused),
          child: Row(
            children: [
              // Console marker for the open category.
              AnimatedContainer(
                duration: settings.sidebarAnimation,
                width: settings.currentMarkerWidth,
                height: settings.currentMarkerHeight,
                decoration: settings.currentMarker(current: isCurrent),
              ),
              SizedBox(width: settings.sidebarMarkerGap),
              Icon(
                icon,
                size: settings.sidebarIconSize,
                color: isCurrent ? colors.accent : colors.muted,
              ),
              SizedBox(width: settings.sidebarGap),
              Expanded(
                child: Text(
                  context.launcher.strings.text(title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.listItem.copyWith(
                    color: isCurrent ? colors.accent : colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsContentPane extends ConsumerStatefulWidget {
  const _SettingsContentPane({
    required this.fixedNav,
    required this.categoryIndex,
    required this.learning,
    required this.gameFolders,
    required this.view,
    required this.settings,
  });

  /// Navigation frozen for previews; null follows [settingsNavProvider].
  final SettingsNavState? fixedNav;
  final int categoryIndex;
  final bool learning;
  final FilePanel? gameFolders;
  final SettingsView view;
  final Settings settings;

  @override
  ConsumerState<_SettingsContentPane> createState() =>
      _SettingsContentPaneState();
}

class _SettingsContentPaneState extends ConsumerState<_SettingsContentPane> {
  final ScrollController _scrollController = ScrollController();

  CatDef get _cat => kSettingsSchema[widget.categoryIndex];

  SettingsNavState get _nav => widget.fixedNav ?? ref.read(settingsNavProvider);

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
    if (widget.fixedNav == null) {
      ref.listenManual(
        settingsNavProvider.select(
          (n) => (n.onContent, n.rowIndex, n.categoryIndex),
        ),
        (previous, next) {
          if (next.$1 && next != previous) _scrollAfterFrame();
        },
      );
    }
  }

  void _scrollAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToRow(animate: true);
    });
  }

  /// One key per row of the open category, to bring the focused one into view.
  List<GlobalKey> _rowKeys = const [];

  /// Scrolls to the focused row; the first one goes back to the top so the
  /// category heading stays visible.
  void _scrollToRow({required bool animate}) {
    if (!_scrollController.hasClients) return;
    final nav = _nav;
    final cat = _cat;
    final rowIndex = nav.rowIndex;
    final selectable = cat.selectableRowIndexesFor(
      widget.settings,
      screenBlanking: widget.view.screenBlanking,
    );
    final duration = animate
        ? context.style.settings.scrollAnimation
        : Duration.zero;
    if (selectable.isEmpty || rowIndex == selectable.first) {
      if (animate) {
        _scrollController.animateTo(
          0,
          duration: duration,
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(0);
      }
      return;
    }
    final target = rowIndex < _rowKeys.length
        ? _rowKeys[rowIndex].currentContext
        : null;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: .35,
      duration: duration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didUpdateWidget(covariant _SettingsContentPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nav = widget.fixedNav;
    final old = oldWidget.fixedNav;
    if (nav != null &&
        old != null &&
        nav.onContent &&
        (nav.rowIndex != old.rowIndex ||
            nav.categoryIndex != old.categoryIndex)) {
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
    final selectable = cat.selectableRowIndexesFor(
      widget.settings,
      screenBlanking: widget.view.screenBlanking,
    );
    if (_rowKeys.length != cat.rows.length) {
      _rowKeys = List.generate(cat.rows.length, (_) => GlobalKey());
    }
    return Stack(
      children: [
        Scrollbar(
          controller: _scrollController,
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: context.style.settings.contentPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CategoryHeading(cat: cat),
                for (var rowIndex = 0; rowIndex < cat.rows.length; rowIndex++)
                  if (cat.rows[rowIndex].isShown(
                    screenBlanking: widget.view.screenBlanking,
                  ))
                    KeyedSubtree(
                      key: _rowKeys[rowIndex],
                      child: _SettingRowHost(
                        fixedNav: widget.fixedNav,
                        cat: cat,
                        rowIndex: rowIndex,
                        selectable: selectable.contains(rowIndex),
                        view: widget.view,
                        settings: widget.settings,
                      ),
                    ),
              ],
            ),
          ),
        ),
        if (widget.learning) const _LearningOverlay(),
        if (widget.gameFolders case final panel?)
          FilePanelView(
            panel: panel,
            items: switch (panel) {
              GameFoldersList(picker: FolderPicker.application) => [
                for (final entry in widget.view.applications) entry.title,
              ],
              _ => widget.settings.gameFolders,
            },
            editing: switch (panel) {
              ApplicationEditor(:final id) =>
                widget.view.applications.where((e) => e.id == id).firstOrNull,
              _ => null,
            },
          ),
      ],
    );
  }
}

/// One row: subscribes only to whether it holds the cursor and, then, to the
/// value being edited, so moving the cursor or adjusting a stepper rebuilds
/// the rows concerned and nothing else.
class _SettingRowHost extends ConsumerWidget {
  const _SettingRowHost({
    required this.fixedNav,
    required this.cat,
    required this.rowIndex,
    required this.selectable,
    required this.view,
    required this.settings,
  });

  final SettingsNavState? fixedNav;
  final CatDef cat;
  final int rowIndex;
  final bool selectable;
  final SettingsView view;
  final Settings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final def = cat.rows[rowIndex];
    if (def.isSectionHeading) return _SectionHeading(label: def.label);
    final fixed = fixedNav;
    final (isSelected, editValue) = fixed != null
        ? (fixed.onContent && fixed.rowIndex == rowIndex, fixed.editValue)
        : ref.watch(
            settingsNavProvider.select((n) {
              final selected = n.onContent && n.rowIndex == rowIndex;
              return (selected, selected ? n.editValue : null);
            }),
          );
    final strings = context.launcher.strings;
    final next = cat.rows
        .skip(rowIndex + 1)
        .where((row) => row.isShown(screenBlanking: view.screenBlanking))
        .firstOrNull;
    final tile = SettingRowTile(
      def: def,
      isSelected: isSelected,
      view: view,
      settings: settings,
      value: def.value?.call(view, settings, strings) ?? '',
      editValue: isSelected ? editValue : null,
      enabled: def.isEnabled(settings),
      showRule: next != null && !next.isSectionHeading,
    );
    return selectable
        ? Touchable(
            target: TouchItem(TouchArea.settingsRow, rowIndex),
            child: tile,
          )
        : tile;
  }
}

class _CategoryHeading extends StatelessWidget {
  const _CategoryHeading({required this.cat});
  final CatDef cat;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    return Padding(
      padding: EdgeInsets.only(bottom: settings.headingBottomPadding),
      child: Row(
        children: [
          Icon(
            cat.icon,
            color: style.colors.accent,
            size: settings.headingIconSize,
          ),
          SizedBox(width: settings.headingGap),
          Text(
            context.launcher.strings.text(cat.title),
            style: style.text.categoryTitle,
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Padding(
      padding: style.settings.sectionHeadingPadding,
      child: Text(
        context.launcher.strings.text(label).toUpperCase(),
        style: style.text.sectionLabel,
      ),
    );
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

class _SettingsHintBar extends StatelessWidget {
  const _SettingsHintBar({required this.nav, required this.settings});
  final SettingsNavState nav;
  final Settings settings;

  /// Label of the A hint for the focused row; null hides it.
  String? _actionLabel() {
    if (!nav.onContent) {
      return nav.category.selectableRowIndexesFor(settings).isNotEmpty
          ? 'Select'
          : null;
    }
    final row = nav.row;
    if (!row.isSelectable) return null;
    if (row.navigates) return 'Open';
    if (row.isCommand) return 'Run';
    if (row.stepper != null) return 'Adjust';
    return 'Change';
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final gap = SizedBox(width: context.style.settings.footerHintGap);
    if (nav.row.stepper case final stepper? when nav.editing) {
      final large = stepper.format(stepper.largeStep);
      return ControllerHintBar(
        children: [
          ControllerHint(
            button: ControllerButtonGlyph.leftRight,
            label: strings.text('Adjust'),
          ),
          gap,
          ControllerHint(button: 'L', label: '−$large'),
          gap,
          ControllerHint(button: 'R', label: '+$large'),
          gap,
          const ControllerHint(button: 'A', label: 'OK'),
          gap,
          ControllerHint(button: 'B', label: strings.text('Cancel')),
        ],
      );
    }
    final action = _actionLabel();
    return ControllerHintBar(
      children: [
        if (action != null) ...[
          ControllerHint(button: 'A', label: strings.text(action)),
          gap,
        ],
        ControllerHint(
          button: 'B',
          label: strings.text(nav.onContent ? 'Back' : 'Close'),
        ),
      ],
    );
  }
}
