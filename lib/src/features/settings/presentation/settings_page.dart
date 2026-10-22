// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/games/application/game_folders_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/game_folders_panel.dart';
import 'package:switch_launcher/src/features/games/presentation/game_folders_panel_view.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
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
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final unit =
            theme.settings.scaleForHeight(constraints.maxHeight) *
            context.launcher.uiScale;
        final sidebarWidth = theme.settings.sidebarWidthFor(
          constraints.maxWidth,
        );
        return ColoredBox(
          color: theme.settings.page,
          child: SafeArea(
            child: Column(
              children: [
                _SettingsHeader(unit: unit),
                Expanded(
                  child: Row(
                    children: [
                      SizedBox(
                        width: sidebarWidth,
                        child: _SettingsSidebarHost(nav: nav, unit: unit),
                      ),
                      Container(
                        width: theme.settings.hairline,
                        color: theme.settings.divider,
                      ),
                      Expanded(
                        child: _SettingsContentHost(
                          nav: nav,
                          gameFolders: gameFolders,
                          view: view,
                          settings: settings,
                          unit: unit,
                        ),
                      ),
                    ],
                  ),
                ),
                _SettingsHintHost(nav: nav, unit: unit),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader({required this.unit});
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    return Container(
      height: theme.settings.headerHeight * unit,
      padding: EdgeInsets.symmetric(
        horizontal: theme.settings.headerHorizontalPadding * unit,
      ),
      margin: EdgeInsets.symmetric(
        horizontal: theme.settings.footerHorizontalPadding * unit * .5,
      ),
      decoration: BoxDecoration(
        color: theme.settings.header,
        border: Border(bottom: BorderSide(color: theme.settings.headerDivider)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.settings_outlined,
            color: theme.onSurface,
            size: theme.settings.headerIconSize * unit,
          ),
          SizedBox(width: theme.settings.headerGap * unit),
          Text(
            strings.text('System Settings'),
            style: theme.scaledTextStyle(
              theme.material.textTheme.displaySmall,
              unit,
              theme.onSurface,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSidebarHost extends ConsumerWidget {
  const _SettingsSidebarHost({required this.nav, required this.unit});
  final SettingsNavState? nav;
  final double unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = nav;
    final current = (fixed ?? ref.watch(settingsNavProvider))!;
    return _SettingsSidebar(
      selectedCategory: current.categoryIndex,
      onContent: current.onContent,
      unit: unit,
    );
  }
}

class _SettingsContentHost extends ConsumerWidget {
  const _SettingsContentHost({
    required this.nav,
    required this.gameFolders,
    required this.view,
    required this.settings,
    required this.unit,
  });
  final SettingsNavState? nav;
  final GameFoldersPanel? gameFolders;
  final SettingsView view;
  final Settings settings;
  final double unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SettingsContentPane(
    nav: nav ?? ref.watch(settingsNavProvider),
    gameFolders: nav == null
        ? ref.watch(gameFoldersPanelProvider)
        : gameFolders,
    view: view,
    settings: settings,
    unit: unit,
  );
}

class _SettingsHintHost extends ConsumerWidget {
  const _SettingsHintHost({required this.nav, required this.unit});
  final SettingsNavState? nav;
  final double unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _SettingsHintBar(nav: nav ?? ref.watch(settingsNavProvider), unit: unit);
}

class _SettingsSidebar extends StatelessWidget {
  const _SettingsSidebar({
    required this.selectedCategory,
    required this.onContent,
    required this.unit,
  });
  final int selectedCategory;
  final bool onContent;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    return ColoredBox(
      color: theme.settings.sidebar,
      child: ListView.builder(
        padding: EdgeInsets.only(
          top: theme.settings.sidebarTopPadding * unit,
          bottom: theme.settings.sidebarBottomPadding * unit,
        ),
        itemCount: kSettingsSchema.length,
        itemBuilder: (context, i) {
          final cat = kSettingsSchema[i];
          return _SidebarItem(
            title: cat.title,
            icon: cat.icon,
            isCurrent: i == selectedCategory,
            dimmed: i == selectedCategory && onContent,
            unit: unit,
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
    required this.unit,
  });
  final String title;
  final IconData icon;
  final bool isCurrent;
  final bool dimmed;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final focused = isCurrent && !dimmed;
    final highlight = isCurrent ? theme.accent : theme.onSurface;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: theme.settings.sidebarItemHorizontalMargin * unit,
        vertical: theme.settings.sidebarItemVerticalMargin * unit,
      ),
      child: FocusFrame(
        active: focused,
        unit: unit,
        radius: theme.settings.cornerRadius * unit,
        child: AnimatedContainer(
          duration: theme.settings.sidebarAnimation,
          height: theme.settings.sidebarItemHeight * unit,
          padding: EdgeInsets.symmetric(
            horizontal: theme.settings.sidebarItemHorizontalPadding * unit,
          ),
          decoration: BoxDecoration(
            color: focused
                ? theme.settings.focusedFill
                : theme.settings.transparent,
            borderRadius: BorderRadius.circular(
              theme.settings.cornerRadius * unit,
            ),
          ),
          child: Row(
            children: [
              // Console marker for the open category.
              AnimatedContainer(
                duration: theme.settings.sidebarAnimation,
                width: theme.settings.currentMarkerWidth * unit,
                height: theme.settings.sidebarItemHeight * unit * .5,
                decoration: BoxDecoration(
                  color: isCurrent ? theme.accent : theme.settings.transparent,
                  borderRadius: BorderRadius.circular(unit * 2),
                ),
              ),
              SizedBox(width: theme.settings.sidebarGap * unit * .7),
              Icon(
                icon,
                size: theme.settings.sidebarIconSize * unit,
                color: isCurrent ? theme.accent : theme.muted,
              ),
              SizedBox(width: theme.settings.sidebarGap * unit),
              Expanded(
                child: Text(
                  strings.text(title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    unit,
                    highlight,
                    weight: FontWeight.w600,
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
    required this.unit,
  });
  final SettingsNavState nav;
  final GameFoldersPanel? gameFolders;
  final SettingsView view;
  final Settings settings;
  final double unit;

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
      (widget.nav.rowIndex *
              context.launcher.theme.settings.rowScrollExtent *
              widget.unit)
          .clamp(0.0, _scrollController.position.maxScrollExtent);

  @override
  void didUpdateWidget(covariant _SettingsContentPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.nav.onContent &&
        widget.nav.rowIndex != oldWidget.nav.rowIndex &&
        _scrollController.hasClients) {
      _scrollController.animateTo(
        _rowOffset(),
        duration: context.launcher.theme.settings.scrollAnimation,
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
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final cat = widget.nav.category;
    return Stack(
      children: [
        ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            theme.settings.contentHorizontalPadding * widget.unit,
            theme.settings.contentTopPadding * widget.unit,
            theme.settings.contentHorizontalPadding * widget.unit,
            theme.settings.contentBottomPadding * widget.unit,
          ),
          itemCount: cat.rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _CategoryHeading(cat: cat, unit: widget.unit);
            }
            final rowIndex = index - 1;
            final def = cat.rows[rowIndex];
            if (def.isSectionHeading) {
              return _SectionHeading(label: def.label, unit: widget.unit);
            }
            final isSelected =
                widget.nav.onContent && rowIndex == widget.nav.rowIndex;
            return _SettingRowTile(
              def: def,
              isSelected: isSelected,
              view: widget.view,
              settings: widget.settings,
              value:
                  def.value?.call(widget.view, widget.settings, strings) ?? '',
              editValue: isSelected ? widget.nav.editValue : null,
              unit: widget.unit,
            );
          },
        ),
        if (widget.nav.learning) _LearningOverlay(unit: widget.unit),
        if (widget.nav.pairingPin case final pin?)
          _PairingOverlay(pin: pin, unit: widget.unit),
        if (widget.gameFolders case final panel?)
          GameFoldersPanelView(
            panel: panel,
            folders: widget.settings.gameFolders,
            unit: widget.unit,
          ),
      ],
    );
  }
}

class _CategoryHeading extends StatelessWidget {
  const _CategoryHeading({required this.cat, required this.unit});
  final CatDef cat;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    return Padding(
      padding: EdgeInsets.only(
        bottom: theme.settings.headingBottomPadding * unit,
      ),
      child: Row(
        children: [
          Icon(
            cat.icon,
            color: theme.accent,
            size: theme.settings.headingIconSize * unit,
          ),
          SizedBox(width: theme.settings.headingGap * unit),
          Text(
            strings.text(cat.title),
            style: theme.scaledTextStyle(
              theme.material.textTheme.headlineSmall,
              unit,
              theme.onSurface,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.label, required this.unit});
  final String label;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final strings = context.launcher.strings;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        theme.settings.rowHorizontalPadding * unit,
        theme.settings.rowBottomMargin * 2 * unit,
        theme.settings.rowHorizontalPadding * unit,
        theme.settings.rowBottomMargin * unit,
      ),
      child: Text(
        strings.text(label).toUpperCase(),
        style: theme
            .scaledTextStyle(
              theme.material.textTheme.bodyLarge,
              unit,
              theme.muted,
              weight: FontWeight.w700,
            )
            .copyWith(letterSpacing: 1.2 * unit),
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
    required this.unit,
    this.editValue,
  });
  final RowDef def;
  final bool isSelected;
  final String value;
  final SettingsView view;
  final Settings settings;
  final double unit;

  /// Value being set with the arrows, shown between chevrons that fade at
  /// the bounds; null when the row does not hold the focus.
  final int? editValue;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.settings.softDivider,
            width: theme.settings.hairline,
          ),
        ),
      ),
      padding: EdgeInsets.symmetric(
        vertical: theme.settings.rowBottomMargin * unit,
      ),
      child: FocusFrame(
        active: isSelected,
        unit: unit,
        radius: theme.settings.cornerRadius * unit,
        child: AnimatedContainer(
          duration: theme.settings.rowAnimation,
          constraints: BoxConstraints(
            minHeight: theme.settings.rowHeight * unit,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: theme.settings.rowHorizontalPadding * unit,
            vertical: theme.settings.rowVerticalPadding * unit,
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? theme.settings.focusedFill
                : theme.settings.transparent,
            borderRadius: BorderRadius.circular(
              theme.settings.cornerRadius * unit,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  strings.text(def.label),
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    unit,
                    theme.onSurface,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              if ((editValue, def.stepper) case (final edited?, final stepper?))
                _Stepper(
                  value: edited,
                  stepper: stepper,
                  unit: unit,
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    unit,
                    theme.accent,
                    weight: FontWeight.w700,
                  ),
                )
              else
                _RowValue(
                  def: def,
                  value: value,
                  view: view,
                  settings: settings,
                  isSelected: isSelected,
                  unit: unit,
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
    required this.unit,
  });
  final RowDef def;
  final String value;
  final SettingsView view;
  final Settings settings;
  final bool isSelected;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final tokens = theme.settings;
    if (def.toggle case final on?) {
      return _SwitchPill(on: on(view, settings), unit: unit);
    }
    final gap = SizedBox(width: tokens.valuePartGap * unit);
    final chevrons = def.cycles && def.isSelectable;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (def.level case final level?) ...[
          _LevelBar(fraction: level(settings), unit: unit),
          gap,
        ],
        if (def.swatch case final swatch?) ...[
          _ColourDot(color: swatch(settings), unit: unit),
          gap,
        ],
        if (def.preview case final preview?) ...[
          _TilePreview(ratio: preview(settings) ?? 16 / 9, unit: unit),
          gap,
        ],
        // The chevrons keep their room when the row is not focused, so the
        // value does not jump as the cursor moves.
        if (chevrons) _Chevron(left: true, shown: isSelected, unit: unit),
        Text(
          value,
          style: theme.scaledTextStyle(
            theme.material.textTheme.bodyLarge,
            unit,
            def.isSelectable ? theme.accent : theme.muted,
            weight: FontWeight.w600,
          ),
        ),
        if (chevrons) _Chevron(left: false, shown: isSelected, unit: unit),
      ],
    );
  }
}

/// A row value that walks through a list: the chevron marks it as a value
/// that changes in place, and lights up with the focus.
class _Chevron extends StatelessWidget {
  const _Chevron({required this.left, required this.shown, required this.unit});
  final bool left;
  final bool shown;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    return Icon(
      left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
      size: theme.settings.valueChevronSize * unit,
      color: theme.accent.withValues(alpha: shown ? 1 : 0),
    );
  }
}

/// An on/off setting: a pill that slides its knob instead of the On/Off text.
class _SwitchPill extends StatelessWidget {
  const _SwitchPill({required this.on, required this.unit});
  final bool on;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final tokens = theme.settings;
    final height = tokens.toggleHeight * unit;
    final inset = tokens.toggleInset * unit;
    final knob = height - inset * 2;
    return AnimatedContainer(
      duration: tokens.rowAnimation,
      width: tokens.toggleWidth * unit,
      height: height,
      padding: EdgeInsets.all(inset),
      alignment: on ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: on ? theme.accent : tokens.transparent,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(
          color: on ? theme.accent : tokens.toggleOffBorder,
          width: tokens.hairline * unit,
        ),
      ),
      child: Container(
        width: knob,
        height: knob,
        decoration: BoxDecoration(
          color: on ? tokens.accentForeground : tokens.toggleKnobOff,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// The accent colour, shown with the name that goes with it.
class _ColourDot extends StatelessWidget {
  const _ColourDot({required this.color, required this.unit});
  final Color color;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final size = theme.settings.swatchSize * unit;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: theme.settings.swatchBorder,
          width: theme.settings.hairline * unit,
        ),
      ),
    );
  }
}

/// A level, filled from the left (sound volume).
class _LevelBar extends StatelessWidget {
  const _LevelBar({required this.fraction, required this.unit});
  final double fraction;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final tokens = theme.settings;
    final height = tokens.levelHeight * unit;
    final radius = BorderRadius.circular(height / 2);
    return Container(
      width: tokens.levelWidth * unit,
      height: height,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: tokens.softDivider,
        borderRadius: radius,
      ),
      child: FractionallySizedBox(
        widthFactor: fraction.clamp(0.0, 1.0),
        heightFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(color: theme.accent, borderRadius: radius),
        ),
      ),
    );
  }
}

/// The tile shape, at the aspect ratio it sets.
class _TilePreview extends StatelessWidget {
  const _TilePreview({required this.ratio, required this.unit});
  final double ratio;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final tokens = theme.settings;
    final height = tokens.previewHeight * unit;
    return Container(
      width: height * ratio,
      height: height,
      decoration: BoxDecoration(
        border: Border.all(
          color: theme.accent.withValues(alpha: .75),
          width: tokens.hairline * unit,
        ),
        borderRadius: BorderRadius.circular(tokens.cornerRadius * unit * 2),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.stepper,
    required this.unit,
    required this.style,
  });
  final int value;
  final RowStepper stepper;
  final double unit;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final size = (style.fontSize ?? 20) * 1.3;
    Icon chevron(IconData icon, bool enabled) => Icon(
      icon,
      size: size,
      color: enabled ? theme.accent : theme.muted.withValues(alpha: .35),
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
  const _LearningOverlay({required this.unit});
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    return ColoredBox(
      color: theme.settings.learningScrim,
      child: Center(
        child: Container(
          width: theme.settings.learningWidth * unit,
          padding: EdgeInsets.all(theme.settings.learningPadding * unit),
          decoration: BoxDecoration(
            color: theme.settings.tile,
            borderRadius: BorderRadius.circular(
              theme.settings.learningCornerRadius * unit,
            ),
            border: Border.all(
              color: theme.accent,
              width: theme.settings.focusBorderWidth * unit,
            ),
            boxShadow: [
              BoxShadow(
                color: theme.accent.withValues(
                  alpha: theme.settings.learningGlowOpacity,
                ),
                blurRadius: theme.settings.learningGlowRadius * unit,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.gamepad_outlined,
                color: theme.accent,
                size: theme.settings.learningIconSize * unit,
              ),
              SizedBox(height: theme.settings.learningTitleGap * unit),
              Text(
                strings.text('Press a button or combo'),
                textAlign: TextAlign.center,
                style: theme.scaledTextStyle(
                  theme.material.textTheme.headlineSmall,
                  unit,
                  theme.onSurface,
                  weight: FontWeight.w700,
                ),
              ),
              SizedBox(height: theme.settings.learningBodyGap * unit),
              Text(
                strings.text('The next gesture will become your Guide button.'),
                textAlign: TextAlign.center,
                style: theme.scaledTextStyle(
                  theme.material.textTheme.bodyLarge,
                  unit,
                  theme.muted,
                ),
              ),
              SizedBox(height: theme.settings.learningHintGap * unit),
              ControllerHint(
                button: 'B',
                label: strings.text('Cancel'),
                unit: unit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PairingOverlay extends StatelessWidget {
  const _PairingOverlay({required this.pin, required this.unit});
  final String pin;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    return ColoredBox(
      color: theme.settings.learningScrim,
      child: Center(
        child: Container(
          width: theme.settings.learningWidth * unit,
          padding: EdgeInsets.all(theme.settings.learningPadding * unit),
          decoration: BoxDecoration(
            color: theme.settings.tile,
            borderRadius: BorderRadius.circular(
              theme.settings.learningCornerRadius * unit,
            ),
            border: Border.all(
              color: theme.accent,
              width: theme.settings.focusBorderWidth * unit,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.link,
                color: theme.accent,
                size: theme.settings.learningIconSize * unit,
              ),
              SizedBox(height: theme.settings.learningTitleGap * unit),
              Text(
                strings.text('Enter this PIN in Sunshine'),
                style: theme.scaledTextStyle(
                  theme.material.textTheme.headlineSmall,
                  unit,
                  theme.onSurface,
                ),
              ),
              SizedBox(height: theme.settings.learningBodyGap * unit),
              Text(
                pin,
                style: TextStyle(
                  color: theme.accent,
                  fontSize: 32 * unit,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 12,
                ),
              ),
              SizedBox(height: theme.settings.learningBodyGap * unit),
              Text(
                strings.text('Waiting for the host…'),
                style: theme.scaledTextStyle(
                  theme.material.textTheme.bodyLarge,
                  unit,
                  theme.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsHintBar extends StatelessWidget {
  const _SettingsHintBar({required this.nav, required this.unit});
  final SettingsNavState nav;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final gap = SizedBox(width: theme.settings.footerHintGap * unit);
    if (nav.row.stepper case final stepper? when nav.editing) {
      final large = stepper.format(stepper.largeStep);
      return ControllerHintBar(
        unit: unit,
        children: [
          ControllerHint(
            button: ControllerButtonGlyph.leftRight,
            label: strings.text('Adjust'),
            unit: unit,
          ),
          gap,
          ControllerHint(button: 'L', label: '−$large', unit: unit),
          gap,
          ControllerHint(button: 'R', label: '+$large', unit: unit),
          gap,
          ControllerHint(button: 'A', label: 'OK', unit: unit),
          gap,
          ControllerHint(
            button: 'B',
            label: strings.text('Cancel'),
            unit: unit,
          ),
        ],
      );
    }
    return ControllerHintBar(
      unit: unit,
      children: [
        if (nav.onContent || nav.category.selectableRowIndexes.isNotEmpty) ...[
          ControllerHint(
            button: 'A',
            label: strings.text(nav.onContent ? 'Change' : 'Select'),
            unit: unit,
          ),
          SizedBox(width: theme.settings.footerHintGap * unit),
        ],
        ControllerHint(
          button: 'B',
          label: strings.text(nav.onContent ? 'Back' : 'Close'),
          unit: unit,
        ),
      ],
    );
  }
}
