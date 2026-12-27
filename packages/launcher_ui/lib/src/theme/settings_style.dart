// Metrics of the Settings screen (and the Controllers screen, which shares
// its frame), expressed at the 1080p reference and resolved at the screen's
// unit: every getter below is already multiplied.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:launcher_ui/src/theme/launcher_surfaces.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class SettingsStyle {
  const SettingsStyle(this.unit, this.colors, this._radii, this._surfaces);

  final double unit;
  final LauncherColors colors;
  final LauncherRadii _radii;
  final LauncherSurfaces _surfaces;

  // --- Frame ---------------------------------------------------------------

  /// Width of the category sidebar.
  double get sidebarWidth => 224 * _px;

  /// Widest the rows of a page grow; the column is centred past it.
  double get contentMaxWidth => 672 * _px;

  // --- Dimensions and spacing ----------------------------------------------

  /// One pixel of the 720p mock-ups.
  double get _px => mockupPixel * unit;

  /// One physical pixel, whatever the unit (separators between regions).
  final double hairline = 1;

  double get headerHeight => 48 * _px;
  double get headerHorizontalPadding => 24 * _px;
  double get headerIconSize => 18 * _px;
  double get headerGap => 10 * _px;
  double get sidebarTopPadding => 16 * _px;
  double get sidebarBottomPadding => 16 * _px;
  double get sidebarItemHeight => 35.5 * _px;
  double get sidebarItemHorizontalMargin => 12 * _px;
  double get sidebarItemVerticalMargin => 2 * _px;
  double get sidebarItemHorizontalPadding => 10 * _px;
  double get sidebarIconSize => 16 * _px;
  double get sidebarGap => 10 * _px;
  double get sidebarBadgeSize => (9 * unit).clamp(6.0, 14.0);
  BoxDecoration get sidebarBadge =>
      BoxDecoration(shape: BoxShape.circle, color: colors.accent);
  double get sidebarSectionTopPadding => 18 * _px;
  double get sidebarSectionBottomPadding => 6 * _px;
  double get contentHorizontalPadding => 28 * _px;
  double get contentTopPadding => 20 * _px;
  double get contentBottomPadding => 20 * _px;
  double get headingBottomPadding => 20 * _px;
  double get headingIconSize => 16 * _px;
  double get headingGap => 10 * _px;

  /// Accent square holding the icon of a page heading.
  double get headingBadgeSize => 32 * _px;

  /// Opacity of a row that has no effect right now (`enabledWhen`).
  double get disabledRowOpacity => .45;
  double get rowBottomMargin => 4 * _px;
  double get rowHorizontalPadding => 12 * _px;
  double get rowVerticalPadding => 10 * _px;
  double get libraryRowHeight => 68 * _px;
  double get emptyStateIconSize => 64 * unit;
  double get rowActionGap => 12 * unit;
  double get learningWidth => 600 * unit;
  double get learningPadding => 38 * unit;
  double get learningIconSize => 54 * unit;
  double get learningTitleGap => 20 * unit;
  double get learningBodyGap => 12 * unit;
  double get learningHintGap => 28 * unit;
  double get folderPanelWidth => 860 * unit;
  double get folderRowHeight => 58 * unit;
  double get footerHeight => 40 * _px;
  double get footerHorizontalPadding => 24 * _px;
  double get footerHintGap => 16 * _px;
  double get hintGap => 6 * _px;
  double get cornerRadius => 3 * unit;

  // --- Top bar and profile card -----------------------------------------------

  /// Between two readings of the top bar, and inside one.
  double get statusGap => 12 * _px;
  double get statusInnerGap => 4 * _px;
  double get statusIconSize => 14 * _px;
  double get statusBatterySize => 16 * _px;

  double get profileAvatarSize => 48 * _px;
  double get profileCardGap => 14 * _px;
  EdgeInsets get profileCardPadding => EdgeInsets.all(16 * _px);
  EdgeInsets get activityRowPadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 8 * _px);

  // --- Library and applications ---------------------------------------------

  /// A line of a grouped card (application, folder): cover or badge, text,
  /// then what can be pressed. Extents hold the hairline between two lines.
  EdgeInsets get groupRowPadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 10 * _px);
  double get groupRowGap => 14 * _px;
  double get applicationRowExtent => 77.5 * _px;
  double get installedRowExtent => 69 * _px;
  double get folderRowExtent => 57 * _px;
  double get folderBadgeSize => 36 * _px;
  double get coverSmallSize => 48 * _px;
  double get coverLargeSize => 68 * _px;
  double get coverGap => 12 * _px;
  double get headerLineGap => 4 * _px;
  double get groupListTopGap => 6 * _px;
  double get metaGap => 6 * _px;
  double get lineGap => 2 * _px;
  double get rowButtonSize => 32 * _px;
  double get rowButtonIconSize => 14 * _px;
  double get favoriteIconSize => 13 * _px;
  double get breadcrumbHeight => 18 * _px;
  EdgeInsets get pillPadding => _surfaces.pillPadding;
  EdgeInsets get primaryButtonPadding => _surfaces.primaryButtonPadding;
  EdgeInsets get codePadding =>
      EdgeInsets.symmetric(horizontal: 8 * _px, vertical: 5 * _px);
  double get codeGap => 6 * _px;

  /// A grouped list keeps the margins of a page, its column centred in
  /// [width]; the ring of a focused line fits in them.
  EdgeInsets groupListPadding(double width) {
    final side = (width - contentMaxWidth) / 2;
    final inset = side < contentHorizontalPadding
        ? contentHorizontalPadding
        : side;
    return EdgeInsets.symmetric(horizontal: inset);
  }

  EdgeInsets get groupFooterPadding => EdgeInsets.only(top: 16 * _px);

  /// Hairline over the edge of a cover.
  BoxDecoration coverOutline(BorderRadius radius) =>
      _surfaces.surfaceOutline(radius, width: hairline);

  /// Square button at the end of a line.
  BoxDecoration get rowButton =>
      BoxDecoration(color: colors.cardIdle, borderRadius: _radii.borderMd);

  /// Button that adds something, and the same once it is done.
  BoxDecoration addButton({required bool enabled}) => BoxDecoration(
    color: enabled ? colors.accentSoft : colors.cardIdle,
    borderRadius: _radii.borderMd,
    border: Border.all(
      color: enabled ? colors.accentBorder : Colors.transparent,
      width: hairline,
    ),
  );

  /// Pane right of the sidebar.
  Color get detailPane => colors.bgDetailPane;

  // --- Derived dimensions ---------------------------------------------------

  /// Height one [libraryRowHeight] row takes in its list, margins and hairline
  /// included: lists are built lazily at this fixed extent.
  double get libraryRowExtent =>
      libraryRowHeight + rowBottomMargin * 2 + hairline;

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
  EdgeInsets get emptyStatePadding => EdgeInsets.all(contentHorizontalPadding);

  double get folderRowGap => 2 * unit;

  EdgeInsets get headerPadding =>
      EdgeInsets.symmetric(horizontal: headerHorizontalPadding);
  EdgeInsets get sidebarPadding =>
      EdgeInsets.only(top: sidebarTopPadding, bottom: sidebarBottomPadding);
  EdgeInsets get sidebarItemMargin => EdgeInsets.symmetric(
    horizontal: sidebarItemHorizontalMargin,
    vertical: sidebarItemVerticalMargin,
  );
  EdgeInsets get sidebarItemPadding =>
      EdgeInsets.symmetric(horizontal: sidebarItemHorizontalPadding);
  EdgeInsets sidebarSectionPadding({required bool first}) =>
      EdgeInsets.fromLTRB(
        sidebarItemHorizontalMargin + sidebarItemHorizontalPadding,
        first ? 0 : sidebarSectionTopPadding,
        sidebarItemHorizontalMargin + sidebarItemHorizontalPadding,
        sidebarSectionBottomPadding,
      );
  EdgeInsets get contentPadding => EdgeInsets.fromLTRB(
    contentHorizontalPadding,
    contentTopPadding,
    contentHorizontalPadding,
    contentBottomPadding,
  );
  EdgeInsets get rowMargin => EdgeInsets.symmetric(vertical: rowBottomMargin);
  EdgeInsets get rowPadding => EdgeInsets.symmetric(
    horizontal: rowHorizontalPadding,
    vertical: rowVerticalPadding,
  );
  EdgeInsets get folderRowPadding =>
      EdgeInsets.symmetric(horizontal: rowHorizontalPadding);
  EdgeInsets get learningCardPadding => EdgeInsets.all(learningPadding);

  // --- Decorations ----------------------------------------------------------

  /// Corners of a cover thumbnail.
  BorderRadius get thumbnailRadius => BorderRadius.circular(cornerRadius * 3);

  /// Rows listed before the folder browser scrolls.
  final int folderVisibleRows = 7;
}
