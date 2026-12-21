// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/games/presentation/file_panel_view.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/theme/settings_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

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
                    const _SettingsHeader(),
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

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader();

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    return Container(
      height: settings.headerHeight,
      padding: settings.headerPadding,
      margin: settings.barMargin,
      decoration: style.surfaces.headerBar,
      child: Row(
        children: [
          Icon(
            Icons.settings_outlined,
            color: style.colors.onSurface,
            size: settings.headerIconSize,
          ),
          SizedBox(width: settings.headerGap),
          Text(
            context.launcher.strings.text('System Settings'),
            style: style.text.screenTitle,
          ),
        ],
      ),
    );
  }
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
    final selectable = cat.selectableRowIndexesFor(widget.settings);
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
    final selectable = cat.selectableRowIndexesFor(widget.settings);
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
    final next = rowIndex + 1 < cat.rows.length ? cat.rows[rowIndex + 1] : null;
    final tile = _SettingRowTile(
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

class _SettingRowTile extends StatelessWidget {
  const _SettingRowTile({
    required this.def,
    required this.isSelected,
    required this.value,
    required this.view,
    required this.settings,
    required this.enabled,
    required this.showRule,
    this.editValue,
  });
  final RowDef def;
  final bool isSelected;
  final bool enabled;

  /// Hairline under the row; left out before a section heading and at the
  /// end of the list.
  final bool showRule;
  final String value;
  final SettingsView view;
  final Settings settings;

  /// Value being set with the arrows, shown between chevrons that fade at
  /// the bounds; null when the row does not hold the focus.
  final int? editValue;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    final description = isSelected && def.description != null
        ? context.launcher.strings.text(def.description!)
        : null;
    return Opacity(
      opacity: enabled ? 1 : metrics.disabledRowOpacity,
      child: Container(
        decoration: showRule ? style.surfaces.rowRule : null,
        padding: metrics.rowMargin,
        child: FocusFrame(
          active: isSelected,
          radius: style.radii.row,
          child: AnimatedContainer(
            duration: metrics.rowAnimation,
            constraints: BoxConstraints(minHeight: metrics.rowHeight),
            padding: metrics.rowPadding,
            decoration: style.surfaces.listRow(focused: isSelected),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.launcher.strings.text(def.label),
                        style: style.text.listItem,
                      ),
                      if (description != null)
                        Text(description, style: style.text.bodyMuted),
                    ],
                  ),
                ),
                if ((editValue, def.stepper) case (
                  final edited?,
                  final stepper?,
                ))
                  _Stepper(
                    value: edited,
                    stepper: stepper,
                    style: style.text.valueEdit,
                  )
                else
                  _RowValue(
                    def: def,
                    value: value,
                    view: view,
                    settings: settings,
                    isSelected: isSelected,
                  ),
                if (def.navigates)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: metrics.navigateChevronSize,
                    color: style.colors.muted,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RowValue extends StatelessWidget {
  const _RowValue({
    required this.def,
    required this.value,
    required this.view,
    required this.settings,
    required this.isSelected,
  });
  final RowDef def;
  final String value;
  final SettingsView view;
  final Settings settings;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    if (def.toggle case final on?) {
      return _SwitchPill(on: on(view, settings));
    }
    final gap = SizedBox(width: style.settings.valuePartGap);
    final chevrons = (def.cycles || def.stepper != null) && def.isSelectable;
    // At rest a stepper shows faint chevrons: ←/→ set it once entered.
    final faint = def.stepper != null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (def.level case final level?) ...[
          _LevelBar(fraction: level(settings)),
          gap,
        ],
        if (def.swatch case final swatch?) ...[
          _ColourDot(color: swatch(settings)),
          gap,
        ],
        if (def.preview case final preview?) ...[
          _TilePreview(ratio: preview(settings) ?? 16 / 9),
          gap,
        ],
        // The chevrons keep their room when the row is not focused, so the
        // value does not jump as the cursor moves.
        if (chevrons) _Chevron(left: true, shown: isSelected, faint: faint),
        Text(
          value,
          style: def.isSelectable ? style.text.value : style.text.valueReadOnly,
        ),
        if (chevrons) _Chevron(left: false, shown: isSelected, faint: faint),
      ],
    );
  }
}

/// A row value that walks through a list: the chevron marks it as a value
/// that changes in place, and lights up with the focus.
class _Chevron extends StatelessWidget {
  const _Chevron({required this.left, required this.shown, this.faint = false});
  final bool left;
  final bool shown;

  /// Stays visible, dimmed, while the row is not focused.
  final bool faint;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Icon(
      left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
      size: settings.valueChevronSize,
      color: settings.valueChevron(shown: shown, faint: faint),
    );
  }
}

/// An on/off setting: a pill that slides its knob instead of the On/Off text.
class _SwitchPill extends StatelessWidget {
  const _SwitchPill({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return AnimatedContainer(
      duration: settings.rowAnimation,
      width: settings.toggleWidth,
      height: settings.toggleHeight,
      padding: EdgeInsets.all(settings.toggleInset),
      alignment: on ? Alignment.centerRight : Alignment.centerLeft,
      decoration: settings.togglePill(on: on),
      child: Container(
        width: settings.toggleKnobSize,
        height: settings.toggleKnobSize,
        decoration: settings.toggleKnob(on: on),
      ),
    );
  }
}

/// The accent colour, shown with the name that goes with it.
class _ColourDot extends StatelessWidget {
  const _ColourDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Container(
      width: settings.swatchSize,
      height: settings.swatchSize,
      decoration: settings.swatch(color),
    );
  }
}

/// A level, filled from the left (sound volume).
class _LevelBar extends StatelessWidget {
  const _LevelBar({required this.fraction});
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Container(
      width: settings.levelWidth,
      height: settings.levelHeight,
      alignment: Alignment.centerLeft,
      decoration: settings.levelTrack,
      child: FractionallySizedBox(
        widthFactor: fraction.clamp(0.0, 1.0),
        heightFactor: 1,
        child: DecoratedBox(decoration: settings.levelFill),
      ),
    );
  }
}

/// The tile shape, at the aspect ratio it sets.
class _TilePreview extends StatelessWidget {
  const _TilePreview({required this.ratio});
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Container(
      width: settings.previewHeight * ratio,
      height: settings.previewHeight,
      decoration: settings.previewOutline,
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.stepper,
    required this.style,
  });
  final int value;
  final RowStepper stepper;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    final size = (style.fontSize ?? 20) * 1.3;
    // Touching a chevron is ←/→ while the value is being set.
    Widget chevron(IconData icon, bool enabled) => Touchable(
      target: TouchKey(
        icon == Icons.chevron_left_rounded ? NavKey.left : NavKey.right,
      ),
      child: Icon(
        icon,
        size: size,
        color: settings.stepperChevron(enabled: enabled),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chevron(Icons.chevron_left_rounded, value > stepper.min),
        // Wide enough for the largest value, so the chevrons do not move.
        SizedBox(
          width: size * stepper.format(stepper.max).length * .5,
          child: Text(
            stepper.format(value),
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
        chevron(Icons.chevron_right_rounded, value < stepper.max),
      ],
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
