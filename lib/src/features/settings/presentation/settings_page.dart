// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/games/presentation/file_panel_view.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/application_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_row_tile.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    this.nav,
    required this.view,
    required this.settings,
    this.browser,
  });

  /// Null means that changing navigation is subscribed to by each region.
  final SettingsNavState? nav;

  /// File browser shown with a fixed [nav] (previews); otherwise the content
  /// pane subscribes to it.
  final FilePanel? browser;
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
                    PageHeaderBar(
                      icon: Icons.settings_outlined,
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
                            child: _SettingsSidebarHost(nav: nav),
                          ),
                          Container(
                            width: style.settings.hairline,
                            color: style.colors.divider,
                          ),
                          Expanded(
                            child: _SettingsContentHost(
                              nav: nav,
                              browser: browser,
                              view: view,
                              settings: settings,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _SettingsHintHost(nav: nav, view: view, settings: settings),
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
    required this.browser,
    required this.view,
    required this.settings,
  });
  final SettingsNavState? nav;
  final FilePanel? browser;
  final SettingsView view;
  final Settings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = nav;
    final (category, learning, subPage) = fixed != null
        ? (fixed.categoryIndex, fixed.learning, fixed.subPage)
        : ref.watch(
            settingsNavProvider.select(
              (n) => (n.categoryIndex, n.learning, n.subPage),
            ),
          );
    final panel = fixed == null ? ref.watch(filePanelProvider) : browser;
    final live = fixed == null ? ref.watch(settingsProvider) : settings;
    final entry = switch (subPage) {
      ApplicationSubPage(:final id) =>
        view.applications.where((e) => e.id == id).firstOrNull,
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
            value: subPage == null ? 0 : 1,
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
              GameFoldersSubPage() => GameFoldersList(
                fixedNav: fixed,
                folders: live.gameFolders,
              ),
              null when kSettingsSchema[category].listsApplications =>
                ApplicationsList(
                  fixedNav: fixed,
                  category: kSettingsSchema[category],
                  applications: view.applications,
                ),
              null => _SettingsContentPane(
                fixedNav: fixed,
                categoryIndex: category,
                view: view,
                settings: live,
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
  const _SettingsHintHost({
    required this.nav,
    required this.view,
    required this.settings,
  });
  final SettingsNavState? nav;
  final SettingsView view;
  final Settings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = nav;
    if (fixed != null) {
      return _SettingsHintBar(nav: fixed, view: view, settings: settings);
    }
    final (onContent, editing, category, row, subPage) = ref.watch(
      settingsNavProvider.select(
        (n) => (n.onContent, n.editing, n.categoryIndex, n.rowIndex, n.subPage),
      ),
    );
    return _SettingsHintBar(
      // The hint bar reads whether a value is being edited, never its value.
      nav: SettingsNavState(
        categoryIndex: category,
        rowIndex: row,
        onContent: onContent,
        editValue: editing ? 0 : null,
        subPage: subPage,
      ),
      view: view,
      settings: ref.watch(settingsProvider),
    );
  }
}

class _SettingsSidebar extends StatefulWidget {
  const _SettingsSidebar({
    required this.selectedCategory,
    required this.onContent,
  });
  final int selectedCategory;
  final bool onContent;

  @override
  State<_SettingsSidebar> createState() => _SettingsSidebarState();
}

/// The categories may not all fit (large interface on a small screen): the
/// open one is kept in view.
class _SettingsSidebarState extends State<_SettingsSidebar> {
  final _keys = [for (final _ in kSettingsSchema) GlobalKey()];

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(covariant _SettingsSidebar old) {
    super.didUpdateWidget(old);
    if (old.selectedCategory != widget.selectedCategory) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _keys[widget.selectedCategory].currentContext;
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
    return ColoredBox(
      color: style.colors.background,
      child: SingleChildScrollView(
        padding: style.settings.sidebarPadding,
        child: Column(
          children: [
            for (var i = 0; i < kSettingsSchema.length; i++)
              KeyedSubtree(
                key: _keys[i],
                child: Touchable(
                  target: TouchItem(TouchArea.settingsCategory, i),
                  child: SidebarItem(
                    title: context.launcher.strings.text(
                      kSettingsSchema[i].title,
                    ),
                    icon: kSettingsSchema[i].icon,
                    isCurrent: i == widget.selectedCategory,
                    dimmed: i == widget.selectedCategory && widget.onContent,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SettingsContentPane extends ConsumerStatefulWidget {
  const _SettingsContentPane({
    required this.fixedNav,
    required this.categoryIndex,
    required this.view,
    required this.settings,
  });

  /// Navigation frozen for previews; null follows [settingsNavProvider].
  final SettingsNavState? fixedNav;
  final int categoryIndex;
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
      missing: widget.view.missingEnhancements,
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
      missing: widget.view.missingEnhancements,
    );
    if (_rowKeys.length != cat.rows.length) {
      _rowKeys = List.generate(cat.rows.length, (_) => GlobalKey());
    }
    return Scrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        // Where the category was scrolled to survives a sub-page.
        key: PageStorageKey('settings-category-${widget.categoryIndex}'),
        controller: _scrollController,
        padding: context.style.settings.contentPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CategoryHeading(
              icon: cat.icon,
              title: context.launcher.strings.text(cat.title),
            ),
            for (var rowIndex = 0; rowIndex < cat.rows.length; rowIndex++)
              if (cat.rows[rowIndex].isShown(
                screenBlanking: widget.view.screenBlanking,
                missing: widget.view.missingEnhancements,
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
    final strings = context.launcher.strings;
    if (def.isSectionHeading) {
      return SectionHeading(label: strings.text(def.label));
    }
    final fixed = fixedNav;
    final (isSelected, editValue) = fixed != null
        ? (fixed.onContent && fixed.rowIndex == rowIndex, fixed.editValue)
        : ref.watch(
            settingsNavProvider.select((n) {
              final selected = n.onContent && n.rowIndex == rowIndex;
              return (selected, selected ? n.editValue : null);
            }),
          );
    final next = cat.rows
        .skip(rowIndex + 1)
        .where(
          (row) => row.isShown(
            screenBlanking: view.screenBlanking,
            missing: view.missingEnhancements,
          ),
        )
        .firstOrNull;
    final tile = SettingRowTile(
      def: def,
      isSelected: isSelected,
      view: view,
      settings: settings,
      value: switch (def.editor) {
        final editor? => editor.label(
          settings,
          editor.position(settings),
          strings,
        ),
        null => def.value?.call(view, settings, strings) ?? '',
      },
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
  const _SettingsHintBar({
    required this.nav,
    required this.view,
    required this.settings,
  });
  final SettingsNavState nav;
  final SettingsView view;
  final Settings settings;

  MenuEntry? get _entry => switch (nav.subPage) {
    ApplicationSubPage(:final id) =>
      view.applications.where((e) => e.id == id).firstOrNull,
    _ => null,
  };

  /// Label of the A hint for the focused row; null hides it.
  String? _actionLabel() {
    final category = nav.category;
    if (!nav.onContent) {
      return category.listsApplications ||
              category.selectableRowIndexesFor(settings).isNotEmpty
          ? 'Select'
          : null;
    }
    switch (nav.subPage) {
      case ApplicationSubPage():
        return switch (kApplicationRows[nav.rowIndex].kind) {
          ApplicationRowKind.text => 'Edit',
          ApplicationRowKind.browse => 'Choose',
          ApplicationRowKind.choice => 'Adjust',
          ApplicationRowKind.toggle => 'Change',
          ApplicationRowKind.remove => 'Remove',
        };
      case GameFoldersSubPage():
        return nav.rowIndex == 0 ? 'Add' : 'Remove';
      case null:
        if (category.listsApplications) {
          return nav.rowIndex == 0 ? 'Add' : 'Open';
        }
    }
    final row = nav.row;
    if (row == null || !row.isSelectable) return null;
    if (row.opensHelp(view.missingEnhancements)) return 'Help';
    if (row.navigates) return 'Open';
    if (row.isCommand) return 'Run';
    if (row.opensKeyboard) return 'Edit';
    if (row.editor != null) return 'Adjust';
    return 'Change';
  }

  /// Label of the Y hint: what it empties on the focused row.
  String? _clearLabel() {
    final entry = _entry;
    if (entry == null || !nav.onContent) return null;
    final row = kApplicationRows[nav.rowIndex];
    if (row.canClear?.call(entry) != true) return null;
    return row.field == ApplicationField.image ? 'No image' : 'Clear';
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final gap = SizedBox(width: context.style.settings.footerHintGap);
    if (nav.editing) {
      // Only numbers have a large step, and only settings have numbers.
      final editor = nav.row?.editor;
      final large = editor == null || editor.largeStep == 0
          ? null
          : editor.label(settings, editor.largeStep, strings);
      return ControllerHintBar(
        children: [
          ControllerHint(
            button: ControllerButtonGlyph.leftRight,
            label: strings.text('Adjust'),
          ),
          gap,
          if (large != null) ...[
            ControllerHint(button: 'L', label: '−$large'),
            gap,
            ControllerHint(button: 'R', label: '+$large'),
            gap,
          ],
          const ControllerHint(button: 'A', label: 'OK'),
          gap,
          ControllerHint(button: 'B', label: strings.text('Cancel')),
        ],
      );
    }
    final action = _actionLabel();
    final clear = _clearLabel();
    final rowOption = nav.onContent ? nav.row?.option : null;
    // Its A already opens the help.
    final option = rowOption?.isMissing(view.missingEnhancements) ?? false
        ? null
        : rowOption;
    return ControllerHintBar(
      children: [
        if (action != null) ...[
          ControllerHint(button: 'A', label: strings.text(action)),
          gap,
        ],
        if (clear != null) ...[
          ControllerHint(button: 'Y', label: strings.text(clear)),
          gap,
        ],
        if (option != null) ...[
          ControllerHint(button: 'Y', label: strings.text('Help')),
          gap,
          ControllerHint(
            button: 'X',
            label: strings.text(
              settings.quickPins.contains(option.key)
                  ? 'Remove from the quick menu'
                  : 'Add to the quick menu',
            ),
          ),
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
