// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    this.nav,
    required this.view,
    required this.settings,
    required this.theme,
    this.strings = const AppStrings('en'),
  });

  /// Null means that changing navigation is subscribed to by each region.
  final SettingsNavState? nav;
  final SettingsView view;
  final Settings settings;
  final LauncherTheme theme;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final unit = theme.settings.scaleForHeight(constraints.maxHeight);
      final sidebarWidth = theme.settings.sidebarWidthFor(constraints.maxWidth);
      return ColoredBox(
        color: theme.settings.page,
        child: SafeArea(
          child: Column(
            children: [
              _SettingsHeader(theme: theme, strings: strings, unit: unit),
              Expanded(
                child: Row(
                  children: [
                    SizedBox(
                      width: sidebarWidth,
                      child: _SettingsSidebarHost(
                        nav: nav,
                        theme: theme,
                        strings: strings,
                        unit: unit,
                      ),
                    ),
                    Container(
                        width: theme.settings.hairline,
                        color: theme.settings.divider),
                    Expanded(
                      child: _SettingsContentHost(
                        nav: nav,
                        view: view,
                        settings: settings,
                        theme: theme,
                        strings: strings,
                        unit: unit,
                      ),
                    ),
                  ],
                ),
              ),
              _SettingsHintHost(
                  nav: nav, theme: theme, strings: strings, unit: unit),
            ],
          ),
        ),
      );
    });
  }
}

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader(
      {required this.theme, required this.strings, required this.unit});
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: theme.settings.headerHeight * unit,
      padding: EdgeInsets.symmetric(
          horizontal: theme.settings.headerHorizontalPadding * unit),
      decoration: BoxDecoration(
        color: theme.settings.header,
        border: Border(bottom: BorderSide(color: theme.settings.headerDivider)),
      ),
      child: Row(
        children: [
          Container(
            width: theme.settings.headerIconBox * unit,
            height: theme.settings.headerIconBox * unit,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: theme.accent,
              boxShadow: [
                BoxShadow(
                    color: theme.accent
                        .withValues(alpha: theme.settings.headerGlowOpacity),
                    blurRadius: theme.settings.headerGlowRadius * unit)
              ],
            ),
            child: Icon(Icons.settings,
                color: theme.settings.accentForeground,
                size: theme.settings.headerIconSize * unit),
          ),
          SizedBox(width: theme.settings.headerGap * unit),
          Text(strings.text('System Settings'),
              style: TextStyle(
                  color: theme.onSurface,
                  fontSize: theme.settings.headerTitleSize * unit,
                  fontWeight: FontWeight.w400)),
          const Spacer(),
          Text('switch launcher',
              style: TextStyle(
                  color: theme.muted,
                  fontSize: theme.settings.brandSize * unit,
                  letterSpacing: theme.settings.brandLetterSpacing)),
        ],
      ),
    );
  }
}

class _SettingsSidebarHost extends ConsumerWidget {
  const _SettingsSidebarHost(
      {required this.nav,
      required this.theme,
      required this.strings,
      required this.unit});
  final SettingsNavState? nav;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = nav;
    final current = (fixed ?? ref.watch(settingsNavProvider))!;
    return _SettingsSidebar(
      selectedCategory: current.categoryIndex,
      onContent: current.onContent,
      theme: theme,
      strings: strings,
      unit: unit,
    );
  }
}

class _SettingsContentHost extends ConsumerWidget {
  const _SettingsContentHost(
      {required this.nav,
      required this.view,
      required this.settings,
      required this.theme,
      required this.strings,
      required this.unit});
  final SettingsNavState? nav;
  final SettingsView view;
  final Settings settings;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SettingsContentPane(
        nav: nav ?? ref.watch(settingsNavProvider),
        view: view,
        settings: settings,
        theme: theme,
        strings: strings,
        unit: unit,
      );
}

class _SettingsHintHost extends ConsumerWidget {
  const _SettingsHintHost(
      {required this.nav,
      required this.theme,
      required this.strings,
      required this.unit});
  final SettingsNavState? nav;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SettingsHintBar(
        nav: nav ?? ref.watch(settingsNavProvider),
        theme: theme,
        strings: strings,
        unit: unit,
      );
}

class _SettingsSidebar extends StatelessWidget {
  const _SettingsSidebar(
      {required this.selectedCategory,
      required this.onContent,
      required this.theme,
      required this.strings,
      required this.unit});
  final int selectedCategory;
  final bool onContent;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: theme.settings.sidebar,
      child: ListView.separated(
        padding: EdgeInsets.only(
            top: theme.settings.sidebarTopPadding * unit,
            bottom: theme.settings.sidebarBottomPadding * unit),
        itemCount: kSettingsSchema.length,
        separatorBuilder: (_, __) => Padding(
          padding: EdgeInsets.symmetric(
              horizontal: theme.settings.sidebarDividerInset * unit),
          child: Divider(
              height: theme.settings.hairline,
              color: theme.settings.softDivider),
        ),
        itemBuilder: (context, i) {
          final cat = kSettingsSchema[i];
          return _SidebarItem(
            title: cat.title,
            icon: cat.icon,
            isCurrent: i == selectedCategory,
            dimmed: i == selectedCategory && onContent,
            theme: theme,
            strings: strings,
            unit: unit,
          );
        },
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem(
      {required this.title,
      required this.icon,
      required this.isCurrent,
      required this.dimmed,
      required this.theme,
      required this.strings,
      required this.unit});
  final String title;
  final IconData icon;
  final bool isCurrent;
  final bool dimmed;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final focused = isCurrent && !dimmed;
    return AnimatedContainer(
      duration: theme.settings.sidebarAnimation,
      height: theme.settings.sidebarItemHeight * unit,
      margin: EdgeInsets.symmetric(
          horizontal: theme.settings.sidebarItemHorizontalMargin * unit,
          vertical: theme.settings.sidebarItemVerticalMargin * unit),
      padding: EdgeInsets.symmetric(
          horizontal: theme.settings.sidebarItemHorizontalPadding * unit),
      decoration: BoxDecoration(
        color: focused
            ? theme.accent.withValues(alpha: theme.settings.focusedFillOpacity)
            : (isCurrent
                ? theme.settings.currentTile
                : theme.settings.transparent),
        borderRadius: BorderRadius.circular(theme.settings.cornerRadius * unit),
        border: Border.all(
            color: focused ? theme.accent : theme.settings.transparent,
            width: theme.settings.focusBorderWidth * unit),
        boxShadow: focused
            ? [
                BoxShadow(
                    color: theme.accent
                        .withValues(alpha: theme.settings.sidebarGlowOpacity),
                    blurRadius: theme.settings.focusGlowRadius * unit)
              ]
            : null,
      ),
      child: Row(
        children: [
          Icon(icon,
              size: theme.settings.sidebarIconSize * unit,
              color: focused || isCurrent ? theme.accent : theme.muted),
          SizedBox(width: theme.settings.sidebarGap * unit),
          Text(strings.text(title),
              style: TextStyle(
                  color: theme.onSurface,
                  fontSize: theme.settings.sidebarLabelSize * unit,
                  fontWeight: focused ? FontWeight.w600 : FontWeight.w500)),
          const Spacer(),
          if (focused)
            Icon(Icons.chevron_right,
                color: theme.accent, size: theme.settings.chevronSize * unit),
        ],
      ),
    );
  }
}

class _SettingsContentPane extends StatefulWidget {
  const _SettingsContentPane(
      {required this.nav,
      required this.view,
      required this.settings,
      required this.theme,
      required this.strings,
      required this.unit});
  final SettingsNavState nav;
  final SettingsView view;
  final Settings settings;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  State<_SettingsContentPane> createState() => _SettingsContentPaneState();
}

class _SettingsContentPaneState extends State<_SettingsContentPane> {
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant _SettingsContentPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.nav.onContent &&
        widget.nav.rowIndex != oldWidget.nav.rowIndex &&
        _scrollController.hasClients) {
      final target = (widget.nav.rowIndex *
              widget.theme.settings.rowScrollExtent *
              widget.unit)
          .clamp(0.0, _scrollController.position.maxScrollExtent);
      _scrollController.animateTo(target,
          duration: widget.theme.settings.scrollAnimation,
          curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cat = widget.nav.category;
    return Stack(
      children: [
        ListView.builder(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
              widget.theme.settings.contentHorizontalPadding * widget.unit,
              widget.theme.settings.contentTopPadding * widget.unit,
              widget.theme.settings.contentHorizontalPadding * widget.unit,
              widget.theme.settings.contentBottomPadding * widget.unit),
          itemCount: cat.rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _CategoryHeading(
                  cat: cat,
                  theme: widget.theme,
                  strings: widget.strings,
                  unit: widget.unit);
            }
            final rowIndex = index - 1;
            final def = cat.rows[rowIndex];
            if (def.isSectionHeading) {
              return _SectionHeading(
                  label: def.label,
                  theme: widget.theme,
                  strings: widget.strings,
                  unit: widget.unit);
            }
            return _SettingRowTile(
              def: def,
              isSelected:
                  widget.nav.onContent && rowIndex == widget.nav.rowIndex,
              value: def.value
                      ?.call(widget.view, widget.settings, widget.strings) ??
                  '',
              theme: widget.theme,
              strings: widget.strings,
              unit: widget.unit,
            );
          },
        ),
        if (widget.nav.learning)
          _LearningOverlay(
              theme: widget.theme, strings: widget.strings, unit: widget.unit),
        if (widget.nav.pairingPin case final pin?)
          _PairingOverlay(
              pin: pin,
              theme: widget.theme,
              strings: widget.strings,
              unit: widget.unit),
      ],
    );
  }
}

class _CategoryHeading extends StatelessWidget {
  const _CategoryHeading(
      {required this.cat,
      required this.theme,
      required this.strings,
      required this.unit});
  final CatDef cat;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: theme.settings.headingBottomPadding * unit),
      child: Row(
        children: [
          Icon(cat.icon,
              color: theme.accent, size: theme.settings.headingIconSize * unit),
          SizedBox(width: theme.settings.headingGap * unit),
          Text(strings.text(cat.title),
              style: TextStyle(
                  color: theme.onSurface,
                  fontSize: theme.settings.headingSize * unit,
                  fontWeight: FontWeight.w400)),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(
      {required this.label,
      required this.theme,
      required this.strings,
      required this.unit});
  final String label;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
          theme.settings.rowHorizontalPadding * unit,
          theme.settings.rowBottomMargin * 2 * unit,
          theme.settings.rowHorizontalPadding * unit,
          theme.settings.rowBottomMargin * unit,
        ),
        child: Text(
          label.toUpperCase(),
          style: TextStyle(
            color: theme.muted,
            fontSize: theme.settings.rowValueSize * unit,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2 * unit,
          ),
        ),
      );
}

class _SettingRowTile extends StatelessWidget {
  const _SettingRowTile(
      {required this.def,
      required this.isSelected,
      required this.value,
      required this.theme,
      required this.strings,
      required this.unit});
  final RowDef def;
  final bool isSelected;
  final String value;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: theme.settings.rowAnimation,
      constraints: BoxConstraints(minHeight: theme.settings.rowHeight * unit),
      margin: EdgeInsets.only(bottom: theme.settings.rowBottomMargin * unit),
      padding: EdgeInsets.symmetric(
          horizontal: theme.settings.rowHorizontalPadding * unit,
          vertical: theme.settings.rowVerticalPadding * unit),
      decoration: BoxDecoration(
        color: isSelected
            ? theme.accent.withValues(alpha: theme.settings.focusedFillOpacity)
            : theme.settings.tile,
        border: Border.all(
            color: isSelected ? theme.accent : theme.settings.tileBorder,
            width: isSelected
                ? theme.settings.focusBorderWidth * unit
                : theme.settings.hairline),
        borderRadius: BorderRadius.circular(theme.settings.cornerRadius * unit),
        boxShadow: isSelected
            ? [
                BoxShadow(
                    color: theme.accent
                        .withValues(alpha: theme.settings.rowGlowOpacity),
                    blurRadius: theme.settings.focusGlowRadius * unit)
              ]
            : null,
      ),
      child: Row(
        children: [
          Expanded(
              child: Text(strings.text(def.label),
                  style: TextStyle(
                      color: theme.onSurface,
                      fontSize: theme.settings.rowLabelSize * unit,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w400))),
          Text(value,
              style: TextStyle(
                  color: def.action != null ? theme.accent : theme.muted,
                  fontSize: theme.settings.rowValueSize * unit,
                  fontWeight: FontWeight.w500)),
          if (def.action != null) ...[
            SizedBox(width: theme.settings.rowActionGap * unit),
            Icon(Icons.chevron_right,
                color: isSelected ? theme.accent : theme.muted,
                size: theme.settings.chevronSize * unit),
          ],
        ],
      ),
    );
  }
}

class _LearningOverlay extends StatelessWidget {
  const _LearningOverlay(
      {required this.theme, required this.strings, required this.unit});
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: theme.settings.learningScrim,
      child: Center(
        child: Container(
          width: theme.settings.learningWidth * unit,
          padding: EdgeInsets.all(theme.settings.learningPadding * unit),
          decoration: BoxDecoration(
            color: theme.settings.tile,
            borderRadius: BorderRadius.circular(
                theme.settings.learningCornerRadius * unit),
            border: Border.all(
                color: theme.accent,
                width: theme.settings.focusBorderWidth * unit),
            boxShadow: [
              BoxShadow(
                color: theme.accent
                    .withValues(alpha: theme.settings.learningGlowOpacity),
                blurRadius: theme.settings.learningGlowRadius * unit,
              ),
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.gamepad_outlined,
                color: theme.accent,
                size: theme.settings.learningIconSize * unit),
            SizedBox(height: theme.settings.learningTitleGap * unit),
            Text(strings.text('Press a button or combo'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: theme.onSurface,
                    fontSize: theme.settings.learningTitleSize * unit,
                    fontWeight: FontWeight.w500)),
            SizedBox(height: theme.settings.learningBodyGap * unit),
            Text(
                strings.text('The next gesture will become your Guide button.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: theme.muted,
                    fontSize: theme.settings.learningBodySize * unit)),
            SizedBox(height: theme.settings.learningHintGap * unit),
            _Hint(
                button: 'B',
                label: strings.text('Cancel'),
                theme: theme,
                unit: unit),
          ]),
        ),
      ),
    );
  }
}

class _PairingOverlay extends StatelessWidget {
  const _PairingOverlay(
      {required this.pin,
      required this.theme,
      required this.strings,
      required this.unit});
  final String pin;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: theme.settings.learningScrim,
        child: Center(
          child: Container(
            width: theme.settings.learningWidth * unit,
            padding: EdgeInsets.all(theme.settings.learningPadding * unit),
            decoration: BoxDecoration(
              color: theme.settings.tile,
              borderRadius: BorderRadius.circular(
                  theme.settings.learningCornerRadius * unit),
              border: Border.all(
                  color: theme.accent,
                  width: theme.settings.focusBorderWidth * unit),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.link,
                  color: theme.accent,
                  size: theme.settings.learningIconSize * unit),
              SizedBox(height: theme.settings.learningTitleGap * unit),
              Text(strings.text('Enter this PIN in Sunshine'),
                  style: TextStyle(
                      color: theme.onSurface,
                      fontSize: theme.settings.learningTitleSize * unit)),
              SizedBox(height: theme.settings.learningBodyGap * unit),
              Text(pin,
                  style: TextStyle(
                      color: theme.accent,
                      fontSize: theme.settings.headingSize * unit,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 12)),
              SizedBox(height: theme.settings.learningBodyGap * unit),
              Text(strings.text('Waiting for the host…'),
                  style: TextStyle(
                      color: theme.muted,
                      fontSize: theme.settings.learningBodySize * unit)),
            ]),
          ),
        ),
      );
}

class _SettingsHintBar extends StatelessWidget {
  const _SettingsHintBar(
      {required this.nav,
      required this.theme,
      required this.strings,
      required this.unit});
  final SettingsNavState nav;
  final LauncherTheme theme;
  final AppStrings strings;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: theme.settings.footerHeight * unit,
      padding: EdgeInsets.symmetric(
          horizontal: theme.settings.footerHorizontalPadding * unit),
      decoration: BoxDecoration(
          color: theme.settings.footer,
          border: Border(top: BorderSide(color: theme.settings.divider))),
      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        if (nav.onContent || nav.category.selectableRowIndexes.isNotEmpty) ...[
          _Hint(
              button: 'A',
              label: strings.text(nav.onContent ? 'Change' : 'Select'),
              theme: theme,
              unit: unit),
          SizedBox(width: theme.settings.footerHintGap * unit),
        ],
        _Hint(
            button: 'B',
            label: strings.text(nav.onContent ? 'Back' : 'Close'),
            theme: theme,
            unit: unit),
      ]),
    );
  }
}

class _ControllerButtonGlyph extends StatelessWidget {
  const _ControllerButtonGlyph(
      {required this.label, required this.theme, required this.unit});
  final String label;
  final LauncherTheme theme;
  final double unit;

  @override
  Widget build(BuildContext context) => Container(
        width: theme.settings.hintButtonSize * unit,
        height: theme.settings.hintButtonSize * unit,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: theme.onSurface,
            width: theme.settings.hintButtonBorderWidth * unit,
          ),
        ),
        child: Text(label,
            textAlign: TextAlign.center,
            style: TextStyle(
                color: theme.onSurface,
                fontSize: theme.settings.hintButtonTextSize * unit,
                fontWeight: FontWeight.w700,
                height: 1)),
      );
}

class _Hint extends StatelessWidget {
  const _Hint(
      {required this.button,
      required this.label,
      required this.theme,
      required this.unit});
  final String button;
  final String label;
  final LauncherTheme theme;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      _ControllerButtonGlyph(label: button, theme: theme, unit: unit),
      SizedBox(width: theme.settings.hintGap * unit),
      Text(label,
          style: TextStyle(
              color: theme.onSurface,
              fontSize: theme.settings.hintTextSize * unit)),
    ]);
  }
}
