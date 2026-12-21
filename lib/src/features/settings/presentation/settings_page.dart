// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/application/game_folders_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/game_folders_panel.dart';
import 'package:switch_launcher/src/features/games/presentation/game_folders_panel_view.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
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
  final GameFoldersPanel? gameFolders;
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
                      child: Row(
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
                    _SettingsHintHost(nav: nav),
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
    final current = (fixed ?? ref.watch(settingsNavProvider))!;
    return _SettingsSidebar(
      selectedCategory: current.categoryIndex,
      onContent: current.onContent,
    );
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
  final GameFoldersPanel? gameFolders;
  final SettingsView view;
  final Settings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SettingsContentPane(
    nav: nav ?? ref.watch(settingsNavProvider),
    gameFolders: nav == null
        ? ref.watch(gameFoldersPanelProvider)
        : gameFolders,
    view: view,
    settings: settings,
  );
}

class _SettingsHintHost extends ConsumerWidget {
  const _SettingsHintHost({required this.nav});
  final SettingsNavState? nav;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _SettingsHintBar(nav: nav ?? ref.watch(settingsNavProvider));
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

class _SettingsContentPane extends StatefulWidget {
  const _SettingsContentPane({
    required this.nav,
    required this.gameFolders,
    required this.view,
    required this.settings,
  });
  final SettingsNavState nav;
  final GameFoldersPanel? gameFolders;
  final SettingsView view;
  final Settings settings;

  @override
  State<_SettingsContentPane> createState() => _SettingsContentPaneState();
}

class _SettingsContentPaneState extends State<_SettingsContentPane> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    // Opened on a low row: start there instead of off screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.nav.onContent && _scrollController.hasClients) {
        _scrollController.jumpTo(_rowOffset());
      }
    });
  }

  double _rowOffset() =>
      (widget.nav.rowIndex * context.style.settings.rowScrollExtent).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );

  @override
  void didUpdateWidget(covariant _SettingsContentPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.nav.onContent &&
        widget.nav.rowIndex != oldWidget.nav.rowIndex &&
        _scrollController.hasClients) {
      _scrollController.animateTo(
        _rowOffset(),
        duration: context.style.settings.scrollAnimation,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final cat = widget.nav.category;
    return Stack(
      children: [
        ListView.builder(
          controller: _scrollController,
          padding: context.style.settings.contentPadding,
          itemCount: cat.rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) return _CategoryHeading(cat: cat);
            final rowIndex = index - 1;
            final def = cat.rows[rowIndex];
            if (def.isSectionHeading) return _SectionHeading(label: def.label);
            final isSelected =
                widget.nav.onContent && rowIndex == widget.nav.rowIndex;
            final tile = _SettingRowTile(
              def: def,
              isSelected: isSelected,
              view: widget.view,
              settings: widget.settings,
              value:
                  def.value?.call(widget.view, widget.settings, strings) ?? '',
              editValue: isSelected ? widget.nav.editValue : null,
            );
            return cat.selectableRowIndexes.contains(rowIndex)
                ? Touchable(
                    target: TouchItem(TouchArea.settingsRow, rowIndex),
                    child: tile,
                  )
                : tile;
          },
        ),
        if (widget.nav.learning) const _LearningOverlay(),
        if (widget.gameFolders case final panel?)
          GameFoldersPanelView(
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
    this.editValue,
  });
  final RowDef def;
  final bool isSelected;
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
    return Container(
      decoration: style.surfaces.rowRule,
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
                child: Text(
                  context.launcher.strings.text(def.label),
                  style: style.text.listItem,
                ),
              ),
              if ((editValue, def.stepper) case (final edited?, final stepper?))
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
            ],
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
    final chevrons = def.cycles && def.isSelectable;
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
        if (chevrons) _Chevron(left: true, shown: isSelected),
        Text(
          value,
          style: def.isSelectable ? style.text.value : style.text.valueReadOnly,
        ),
        if (chevrons) _Chevron(left: false, shown: isSelected),
      ],
    );
  }
}

/// A row value that walks through a list: the chevron marks it as a value
/// that changes in place, and lights up with the focus.
class _Chevron extends StatelessWidget {
  const _Chevron({required this.left, required this.shown});
  final bool left;
  final bool shown;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Icon(
      left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
      size: settings.valueChevronSize,
      color: settings.valueChevron(shown: shown),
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
  const _SettingsHintBar({required this.nav});
  final SettingsNavState nav;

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
    return ControllerHintBar(
      children: [
        if (nav.onContent || nav.category.selectableRowIndexes.isNotEmpty) ...[
          ControllerHint(
            button: 'A',
            label: strings.text(nav.onContent ? 'Change' : 'Select'),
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
