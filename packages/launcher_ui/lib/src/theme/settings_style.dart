// Metrics of the Settings screen (and the Controllers screen, which shares
// its frame), expressed at the 1080p reference and resolved at the screen's
// unit: every getter below is already multiplied.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class SettingsStyle {
  const SettingsStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  // --- Responsive frame (functions of the viewport, not of the unit) -------

  static const double referenceHeight = 1080;
  static const double minimumScale = .72;
  static const double maximumScale = 1.35;
  static const double sidebarFraction = .305;
  static const double sidebarMinimumWidth = 290;
  static const double sidebarMaximumWidth = 520;

  /// Unit of a Settings (or Controllers) screen given [height] and the
  /// interface size chosen by the user.
  static double unitFor(double height, double uiScale) =>
      (height / referenceHeight).clamp(minimumScale, maximumScale) * uiScale;

  /// Width of the category sidebar in a screen [width] wide.
  static double sidebarWidthFor(double width) =>
      (width * sidebarFraction).clamp(sidebarMinimumWidth, sidebarMaximumWidth);

  // --- Dimensions and spacing ----------------------------------------------

  /// One physical pixel, whatever the unit (separators between regions).
  final double hairline = 1;

  double get headerHeight => 104 * unit;
  double get headerHorizontalPadding => 48 * unit;
  double get headerIconBox => 46 * unit;
  double get headerIconSize => 40 * unit;
  double get headerGap => 18 * unit;
  double get sidebarTopPadding => 20 * unit;
  double get sidebarBottomPadding => 18 * unit;
  double get sidebarDividerInset => 30 * unit;
  double get sidebarItemHeight => 66 * unit;
  double get sidebarItemHorizontalMargin => 14 * unit;
  double get sidebarItemVerticalMargin => 3 * unit;
  double get sidebarItemHorizontalPadding => 12 * unit;
  double get sidebarIconSize => 28 * unit;
  double get sidebarGap => 18 * unit;
  double get sidebarSectionFirstTopPadding => 4 * unit;
  double get sidebarSectionRuleTopPadding => 14 * unit;
  double get sidebarSectionRuleBottomPadding => 10 * unit;
  double get sidebarSectionBottomPadding => 4 * unit;
  double get breadcrumbSeparatorGap => 6 * unit;
  double get chevronSize => 27 * unit;
  double get valueChevronSize => 24 * unit;
  double get stepperTextMinWidth => 52 * unit;
  double get contentHorizontalPadding => 52 * unit;
  double get contentTopPadding => 38 * unit;
  double get contentBottomPadding => 30 * unit;
  double get headingBottomPadding => 28 * unit;
  double get headingIconSize => 38 * unit;
  double get headingGap => 18 * unit;
  double get rowHeight => 74 * unit;
  double get navigateChevronSize => 32 * unit;
  double get sectionHeadingTopPadding => 30 * unit;

  /// Opacity of a row that has no effect right now (`enabledWhen`).
  double get disabledRowOpacity => .45;
  double get rowBottomMargin => 8 * unit;
  double get currentMarkerWidth => 5 * unit;
  double get rowHorizontalPadding => 24 * unit;
  double get rowVerticalPadding => 16 * unit;
  double get libraryRowHeight => 92 * unit;
  double get libraryRowGap => 24 * unit;
  double get thumbnailSize => 68 * unit;
  double get thumbnailIconSize => 32 * unit;
  double get headerCoverSize => 168 * unit;
  double get subPageHeaderGap => 32 * unit;
  double get emptyStateIconSize => 64 * unit;
  double get rowActionGap => 12 * unit;
  double get valuePartGap => 14 * unit;
  double get toggleWidth => 62 * unit;
  double get toggleHeight => 34 * unit;
  double get toggleInset => 4 * unit;
  double get swatchSize => 22 * unit;
  double get levelWidth => 120 * unit;
  double get levelHeight => 10 * unit;
  double get previewHeight => 34 * unit;
  double get learningWidth => 600 * unit;
  double get learningPadding => 38 * unit;
  double get learningIconSize => 54 * unit;
  double get learningTitleGap => 20 * unit;
  double get learningBodyGap => 12 * unit;
  double get learningHintGap => 28 * unit;
  double get folderPanelWidth => 860 * unit;
  double get folderRowHeight => 58 * unit;
  double get footerHeight => 84 * unit;
  double get footerHorizontalPadding => 42 * unit;
  double get footerHintGap => 30 * unit;
  double get hintButtonSize => 30 * unit;
  double get hintButtonBorderWidth => 1.5 * unit;
  double get hintGap => 9 * unit;
  double get cornerRadius => 3 * unit;
  double get learningCornerRadius => 4 * unit;
  double get focusBorderWidth => 3 * unit;
  double get focusGlowRadius => 10 * unit;
  double get headerGlowRadius => 14 * unit;
  double get learningGlowRadius => 22 * unit;

  // --- Derived dimensions ---------------------------------------------------

  /// Height one [libraryRowHeight] row takes in its list, margins and hairline
  /// included: lists are built lazily at this fixed extent.
  double get libraryRowExtent =>
      libraryRowHeight + rowBottomMargin * 2 + hairline;

  EdgeInsets get libraryRowPadding =>
      EdgeInsets.symmetric(horizontal: rowHorizontalPadding);

  /// A list page: its heading stays put above the scrolling rows.
  EdgeInsets get listHeadingPadding => EdgeInsets.fromLTRB(
    contentHorizontalPadding,
    contentTopPadding,
    contentHorizontalPadding,
    0,
  );
  EdgeInsets get listPadding => EdgeInsets.fromLTRB(
    contentHorizontalPadding,
    rowBottomMargin,
    contentHorizontalPadding,
    contentBottomPadding,
  );
  EdgeInsets get breadcrumbPadding =>
      EdgeInsets.only(bottom: headingBottomPadding);
  EdgeInsets get subPageHeaderPadding =>
      EdgeInsets.symmetric(horizontal: rowHorizontalPadding);
  EdgeInsets get emptyStatePadding => EdgeInsets.all(contentHorizontalPadding);

  /// Scaled one-pixel stroke (outlines of small controls).
  double get stroke => 1 * unit;

  /// Side margin of the header and footer bars.
  double get barInset => footerHorizontalPadding * .5;

  double get sidebarMarkerGap => sidebarGap * .7;
  double get currentMarkerHeight => sidebarItemHeight * .5;
  double get currentMarkerRadius => 2 * unit;
  double get folderRowGap => 2 * unit;

  EdgeInsets get headerPadding =>
      EdgeInsets.symmetric(horizontal: headerHorizontalPadding);
  EdgeInsets get barMargin => EdgeInsets.symmetric(horizontal: barInset);
  EdgeInsets get sidebarPadding =>
      EdgeInsets.only(top: sidebarTopPadding, bottom: sidebarBottomPadding);
  EdgeInsets get sidebarItemMargin => EdgeInsets.symmetric(
    horizontal: sidebarItemHorizontalMargin,
    vertical: sidebarItemVerticalMargin,
  );
  EdgeInsets get sidebarItemPadding =>
      EdgeInsets.symmetric(horizontal: sidebarItemHorizontalPadding);
  EdgeInsets get sidebarSectionRuleMargin => EdgeInsets.fromLTRB(
    sidebarItemHorizontalMargin + sidebarItemHorizontalPadding,
    sidebarSectionRuleTopPadding,
    sidebarItemHorizontalMargin + sidebarItemHorizontalPadding,
    sidebarSectionRuleBottomPadding,
  );
  EdgeInsets sidebarSectionPadding({required bool first}) =>
      EdgeInsets.fromLTRB(
        sidebarItemHorizontalMargin + sidebarItemHorizontalPadding,
        first ? sidebarSectionFirstTopPadding : 0,
        sidebarItemHorizontalMargin + sidebarItemHorizontalPadding,
        sidebarSectionBottomPadding,
      );
  EdgeInsets get contentPadding => EdgeInsets.fromLTRB(
    contentHorizontalPadding,
    contentTopPadding,
    contentHorizontalPadding,
    contentBottomPadding,
  );
  EdgeInsets get sectionHeadingPadding => EdgeInsets.fromLTRB(
    rowHorizontalPadding,
    sectionHeadingTopPadding,
    rowHorizontalPadding,
    rowBottomMargin,
  );
  EdgeInsets get rowMargin => EdgeInsets.symmetric(vertical: rowBottomMargin);
  EdgeInsets get rowPadding => EdgeInsets.symmetric(
    horizontal: rowHorizontalPadding,
    vertical: rowVerticalPadding,
  );
  EdgeInsets get folderRowPadding =>
      EdgeInsets.symmetric(horizontal: rowHorizontalPadding);
  EdgeInsets get learningCardPadding => EdgeInsets.all(learningPadding);

  /// Knob of the on/off pill: the pill's height less its inset on both sides.
  double get toggleKnobSize => toggleHeight - toggleInset * 2;

  // --- Decorations ----------------------------------------------------------

  /// Marker bar of the open category in the sidebar.
  BoxDecoration currentMarker({required bool current}) => BoxDecoration(
    color: current ? colors.accent : Colors.transparent,
    borderRadius: BorderRadius.circular(currentMarkerRadius),
  );

  /// On/off pill: filled with the accent when on, outlined when off.
  BoxDecoration togglePill({required bool on}) => BoxDecoration(
    color: on ? colors.accent : Colors.transparent,
    borderRadius: BorderRadius.circular(toggleHeight / 2),
    border: Border.all(
      color: on ? colors.accent : colors.controlOffBorder,
      width: stroke,
    ),
  );

  BoxDecoration toggleKnob({required bool on}) => BoxDecoration(
    color: on ? colors.onAccent : colors.controlOffKnob,
    shape: BoxShape.circle,
  );

  /// Colour dot showing the accent next to its name.
  BoxDecoration swatch(Color color) => BoxDecoration(
    color: color,
    shape: BoxShape.circle,
    border: Border.all(color: colors.swatchBorder, width: stroke),
  );

  /// Empty part of a level bar and its filled part.
  BoxDecoration get levelTrack => BoxDecoration(
    color: colors.dividerSoft,
    borderRadius: BorderRadius.circular(levelHeight / 2),
  );
  BoxDecoration get levelFill => BoxDecoration(
    color: colors.accent,
    borderRadius: BorderRadius.circular(levelHeight / 2),
  );

  /// Corners of a cover thumbnail.
  BorderRadius get thumbnailRadius => BorderRadius.circular(cornerRadius * 3);

  /// Box of the icon standing for a cover.
  BoxDecoration get thumbnailBox =>
      BoxDecoration(color: colors.dividerSoft, borderRadius: thumbnailRadius);

  /// Outline of the tile shape preview.
  BoxDecoration get previewOutline => BoxDecoration(
    border: Border.all(
      color: colors.accent.withValues(alpha: .75),
      width: stroke,
    ),
    borderRadius: BorderRadius.circular(cornerRadius * 2),
  );

  /// Framed tile of the game-folders panel (accent outline, no glow).
  BoxDecoration get folderPanel => BoxDecoration(
    color: colors.tile,
    borderRadius: BorderRadius.circular(learningCornerRadius),
    border: Border.all(color: colors.accent, width: focusBorderWidth),
  );

  /// Chevron of an editable row value: dimmed until the row holds the focus.
  Color valueChevron({required bool lit}) =>
      lit ? colors.accent : colors.muted.withValues(alpha: .35);

  /// Chevron beside a value being stepped: dimmed at the bounds.
  Color stepperChevron({required bool enabled}) =>
      enabled ? colors.accent : colors.muted.withValues(alpha: .35);

  /// Rows listed before the folder browser scrolls.
  final int folderVisibleRows = 7;
}
