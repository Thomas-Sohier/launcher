// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/games/presentation/file_panel_view.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/application_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_row_tile.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// The page frozen in one state, for previews.
typedef SettingsPreview = ({
  SettingsNavState nav,
  SettingsView view,
  Settings settings,
  FilePanel? browser,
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
                            child: _SettingsSidebar(fixedNav: preview?.nav),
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
        ? (fixed.categoryIndex, fixed.learning, fixed.subPage)
        : ref.watch(
            settingsNavProvider.select(
              (n) => (n.categoryIndex, n.learning, n.subPage),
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
                folders: settings.gameFolders,
              ),
              null when kSettingsSchema[category].listsApplications =>
                ApplicationsList(
                  fixedNav: fixed,
                  category: kSettingsSchema[category],
                  applications: structure.applications,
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
  Widget build(BuildContext context, WidgetRef ref) => _SettingsHintBar(
    hints: switch (preview) {
      final preview? => settingsHints(
        preview.nav,
        preview.view.structure,
        preview.settings,
        context.launcher.strings,
      ),
      null => ref.watch(settingsHintsProvider),
    },
  );
}

/// The categories may not all fit (large interface on a small screen): the
/// open one is kept in view.
class _SettingsSidebar extends ConsumerStatefulWidget {
  const _SettingsSidebar({required this.fixedNav});

  /// Navigation frozen for previews; null follows [settingsNavProvider].
  final SettingsNavState? fixedNav;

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
    return ColoredBox(
      color: style.colors.background,
      child: SingleChildScrollView(
        padding: style.settings.sidebarPadding,
        child: Column(
          children: [
            for (var i = 0; i < kSettingsSchema.length; i++)
              KeyedSubtree(
                key: _keys[i],
                child: _SidebarCategory(fixedNav: widget.fixedNav, index: i),
              ),
          ],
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
    return Touchable(
      target: TouchItem(TouchArea.settingsCategory, index),
      child: SidebarItem(
        title: context.launcher.strings.text(category.title),
        icon: category.icon,
        isCurrent: current,
        dimmed: dimmed,
      ),
    );
  }
}

class _SettingsContentPane extends ConsumerStatefulWidget {
  const _SettingsContentPane({
    required this.preview,
    required this.categoryIndex,
    required this.structure,
    required this.settings,
  });

  /// Page frozen for previews; null follows the providers.
  final SettingsPreview? preview;
  final int categoryIndex;
  final SettingsStructure structure;
  final Settings settings;

  @override
  ConsumerState<_SettingsContentPane> createState() =>
      _SettingsContentPaneState();
}

class _SettingsContentPaneState extends ConsumerState<_SettingsContentPane> {
  final ScrollController _scrollController = ScrollController();

  CatDef get _cat => kSettingsSchema[widget.categoryIndex];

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
      screenBlanking: widget.structure.screenBlanking,
      chargeLimit: widget.structure.chargeLimit,
      missing: widget.structure.missingEnhancements,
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
      screenBlanking: widget.structure.screenBlanking,
      chargeLimit: widget.structure.chargeLimit,
      missing: widget.structure.missingEnhancements,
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
                screenBlanking: widget.structure.screenBlanking,
                chargeLimit: widget.structure.chargeLimit,
                missing: widget.structure.missingEnhancements,
              ))
                KeyedSubtree(
                  key: _rowKeys[rowIndex],
                  child: _SettingRowHost(
                    preview: widget.preview,
                    cat: cat,
                    rowIndex: rowIndex,
                    selectable: selectable.contains(rowIndex),
                    structure: widget.structure,
                    settings: widget.settings,
                  ),
                ),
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
    required this.cat,
    required this.rowIndex,
    required this.selectable,
    required this.structure,
    required this.settings,
  });

  final SettingsPreview? preview;
  final CatDef cat;
  final int rowIndex;
  final bool selectable;
  final SettingsStructure structure;
  final Settings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final def = cat.rows[rowIndex];
    final strings = context.launcher.strings;
    if (def.isSectionHeading) {
      return SectionHeading(label: strings.text(def.label));
    }
    final fixed = preview?.nav;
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
            screenBlanking: structure.screenBlanking,
            chargeLimit: structure.chargeLimit,
            missing: structure.missingEnhancements,
          ),
        )
        .firstOrNull;
    final missing = def.opensHelp(structure.missingEnhancements);
    (String, bool?) read(SettingsView view) => (
      def.value?.call(view, settings, strings) ?? '',
      missing ? null : def.toggle?.call(view, settings),
    );
    // The About rows report the display the kiosk runs on: only the screen
    // knows its size.
    final screenSize =
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    final (reading, on) = switch (preview) {
      final preview? => read(preview.view),
      null => ref.watch(
        settingsViewProvider.select((v) => read(v.withScreenSize(screenSize))),
      ),
    };
    final tile = SettingRowTile(
      def: def,
      isSelected: isSelected,
      on: on,
      settings: settings,
      value: switch (def.editor) {
        final editor? => editor.label(
          settings,
          editor.position(settings),
          strings,
        ),
        null => reading,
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
  const _SettingsHintBar({required this.hints});

  final List<SettingsHint> hints;

  @override
  Widget build(BuildContext context) {
    final gap = SizedBox(width: context.style.settings.footerHintGap);
    return ControllerHintBar(
      children: [
        for (final (index, hint) in hints.indexed) ...[
          if (index > 0) gap,
          ControllerHint(button: hint.button, label: hint.label),
        ],
      ],
    );
  }
}
