// Styles of the home screen: tiles, dock, status bar, footer.
//
// The geometry of the home (tile size, gaps, rows) is layout and stays in
// ResponsiveMetrics; what is styling — text, badges, avatar, dock discs — is
// here. Sizes are read on the 1280x720 mock-up (`12 * _px`), with a legibility
// floor for screens smaller than it.

import 'dart:math' as math;

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:launcher_ui/src/theme/launcher_surfaces.dart';
import 'package:launcher_ui/src/theme/launcher_theme.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class HomeStyle {
  const HomeStyle(this.unit, this.colors, this._radii, this._surfaces);

  final double unit;
  final LauncherColors colors;
  final LauncherRadii _radii;
  final LauncherSurfaces _surfaces;

  /// One pixel of the 1280x720 mock-ups.
  double get _px => mockupPixel * unit;

  // --- Sizes (also the unit of the icons laid out next to the text) --------

  /// Selected tile's name.
  double get titleSize => math.max(16, 22 * _px);

  /// Detail after the selected tile's name.
  double get subtitleSize => math.max(10, 12 * _px);

  /// Status bar, footer and last-launch line.
  double get statusSize => math.max(10, 11 * _px);

  /// Pills on the tiles.
  double get badgeSize => math.max(9, 10 * _px);

  /// Glyphs of the status capsule, and its battery glyph.
  double get statusIconSize => 14 * _px;
  double get statusBatterySize => 16 * _px;

  double get statusInnerGap => 4 * _px;
  EdgeInsets get statusPadding =>
      EdgeInsets.symmetric(horizontal: 12 * _px, vertical: 6 * _px);
  double get statusBarGap => 12 * _px;

  /// Button of the section filters.
  EdgeInsets get filterPadding =>
      EdgeInsets.symmetric(horizontal: 12 * _px, vertical: 4 * _px);

  /// Title band: between the name and its metadata, and the favourite star.
  double get titleMetaGap => 12 * _px;
  double get favoriteIconSize => 14 * _px;
  double get favoriteGap => 4 * _px;

  /// Footer: gamepad glyph, gap between two hints, gap inside a hint.
  double get footerIconSize => 14 * _px;
  double get footerHintGap => 28 * _px;
  double get footerGap => 10 * _px;

  /// Between the footer's gamepad glyph and the battery after it.
  double get footerBatteryGap => footerGap / 2;

  /// Share of the footer its hints may take.
  double get footerHintsMaxFraction => .72;

  /// Around a dock button, half of [gap] on each side.
  EdgeInsets dockButtonPadding(double gap) =>
      EdgeInsets.symmetric(horizontal: gap / 2);

  /// How far the name of a dock button may reach on each side of its disc of
  /// [size].
  double dockLabelOverhang(double size) => size * 1.5;

  double get lastLaunchIconGap => statusIconSize * .45;

  /// The person shown in an avatar of [size] without a name.
  double avatarGlyphSize(double size) => size * .62;

  /// The bolt beside a battery icon of [size].
  double chargeBoltSize(double size) => size * .8;

  /// The cross over the icon of [size] of a dead wired link: its side, and how
  /// far it sticks out of the icon.
  double deadLinkMarkSize(double size) => size * .5;
  double deadLinkMarkRight(double size) => size * .12;
  double deadLinkMarkBottom(double size) => size * .08;

  double get dockLabelSize => math.max(10, 11 * _px);

  // --- Text -----------------------------------------------------------------

  /// Name of the selected tile, above the row.
  TextStyle get selectedTitle => TextStyle(
    color: colors.onSurface,
    fontSize: titleSize,
    fontWeight: FontWeight.w600,
    letterSpacing: -.025 * titleSize,
    height: 1.5,
  );

  /// Detail (subtitle, application count) after [selectedTitle].
  TextStyle get selectedSubtitle => TextStyle(
    color: colors.muted,
    fontSize: subtitleSize,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.5,
  );

  /// Room on both sides of the dot between two metadata.
  double get metaDotGap => 4 * _px;

  /// Dot between two metadata.
  TextStyle get metaSeparator =>
      selectedSubtitle.copyWith(color: colors.onSurface.withValues(alpha: .25));

  /// Play time: fixed-width figures.
  TextStyle get metaFigures => selectedSubtitle.copyWith(
    fontFamily: LauncherTheme.monoFamily,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// "Favorite", at the right of the title band.
  TextStyle get favoriteLabel => TextStyle(
    color: colors.accent,
    fontSize: statusSize,
    fontWeight: FontWeight.w500,
    height: 1.5,
  );

  /// Player's name and machine, beside the profile picture.
  TextStyle get userName => TextStyle(
    color: colors.onSurface,
    fontSize: subtitleSize,
    fontWeight: FontWeight.w500,
    height: 1.5,
  );
  TextStyle get deviceName =>
      userName.copyWith(color: colors.muted, fontWeight: FontWeight.w400);

  /// Name of a section in the filter bar.
  TextStyle filterLabel({required bool active}) => TextStyle(
    color: active ? colors.accentOn : colors.muted,
    fontSize: statusSize,
    fontWeight: FontWeight.w600,
    height: 1.5,
  );

  /// "No apps configured".
  TextStyle get emptyRow =>
      TextStyle(color: colors.muted, fontSize: math.max(12, 14 * _px));

  /// Clock, batteries: fixed-width figures, so the text does not shift.
  TextStyle get status => TextStyle(
    color: colors.onSurface,
    fontFamily: LauncherTheme.monoFamily,
    fontSize: statusSize,
    fontWeight: FontWeight.w500,
    height: 1.5,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  TextStyle get statusDate =>
      status.copyWith(color: colors.muted, fontWeight: FontWeight.w400);

  TextStyle get statusMuted =>
      status.copyWith(color: colors.rowIcon, fontWeight: FontWeight.w400);

  /// Name of the section or folder, in the footer.
  TextStyle get footerSection => TextStyle(
    color: colors.onSurface,
    fontSize: statusSize,
    fontWeight: FontWeight.w500,
    height: 1.5,
  );

  /// Name of the focused dock button.
  TextStyle get dockLabel => TextStyle(
    color: colors.accent,
    fontSize: dockLabelSize,
    fontWeight: FontWeight.w600,
  );

  /// Initial letter of a generated tile cover, [tileHeight] tall.
  TextStyle tileMonogram(double tileHeight) => TextStyle(
    color: colors.onArtwork.withValues(alpha: .95),
    fontSize: tileHeight * .44,
    fontWeight: FontWeight.w800,
    height: 1,
  );

  /// Title printed on a generated tile cover.
  TextStyle tileCaption(double tileHeight) => TextStyle(
    color: colors.onArtwork.withValues(alpha: .85),
    fontSize: tileHeight * .075,
    fontWeight: FontWeight.w700,
  );

  /// Child count in the fourth cell of a folder tile.
  TextStyle folderCount(double tileHeight) => TextStyle(
    color: colors.onSurface,
    fontSize: tileHeight * .12,
    fontWeight: FontWeight.w800,
    height: 1,
  );

  /// Text of a pill ([TileBadge], session indicator) at [fontSize].
  TextStyle pillText(double fontSize, {bool spaced = false}) => TextStyle(
    color: colors.onArtwork,
    fontSize: fontSize,
    fontWeight: FontWeight.w800,
    letterSpacing: spaced ? fontSize * .04 : 0,
    height: 1,
  );

  /// Initial inside the profile picture, [size] wide.
  TextStyle avatarInitial(double size) => TextStyle(
    color: colors.onSurface,
    fontSize: size * 13 / 36,
    fontWeight: FontWeight.w700,
    height: 1,
  );

  // --- Surfaces -------------------------------------------------------------

  /// Rounded clip of a tile of corner [radius] (layout: from the tile size).
  BorderRadius tileBorder(double radius) => BorderRadius.circular(radius);

  /// Subtle hairline border framing every tile cover against the dark canvas.
  BoxDecoration tileOutline(double radius) =>
      _surfaces.surfaceOutline(tileBorder(radius));

  /// Rounded clip of a thumbnail inside a folder tile.
  BorderRadius folderCellBorder(double tileHeight) =>
      BorderRadius.circular(tileHeight * .02);

  /// Empty cell of a folder tile.
  BoxDecoration folderCell(double tileHeight) => BoxDecoration(
    color: colors.surface,
    borderRadius: folderCellBorder(tileHeight),
  );

  /// Pill showing a badge ("Steam", count…) over artwork.
  BoxDecoration badge(double fontSize) => BoxDecoration(
    color: colors.shadow.withValues(alpha: .62),
    borderRadius: BorderRadius.circular(fontSize * .35),
  );

  /// Pill saying the retained session is paused.
  BoxDecoration sessionIndicator(double fontSize) => BoxDecoration(
    color: colors.shadow.withValues(alpha: .72),
    borderRadius: BorderRadius.circular(fontSize),
    border: Border.all(color: colors.accent.withValues(alpha: .8)),
  );

  /// Disc behind the favourites star.
  BoxDecoration get favoriteStar => BoxDecoration(
    color: colors.shadow.withValues(alpha: .62),
    shape: BoxShape.circle,
  );

  /// Round profile picture, [size] wide: neutral, or on the colour [base]
  /// picked by the player.
  BoxDecoration avatar(Color? base, double size) => BoxDecoration(
    shape: BoxShape.circle,
    color: base ?? colors.surface,
    border: Border.all(
      color: colors.onSurface.withValues(alpha: .15),
      width: _hairline,
    ),
  );

  double get _hairline => _px.clamp(1.0, 3.0);

  /// Capsule holding the status items, and the bar of section filters.
  BoxDecoration get statusCapsule => BoxDecoration(
    color: colors.surface.withValues(alpha: .8),
    borderRadius: _radii.borderMd,
    border: Border.all(color: colors.borderSubtle, width: _hairline),
  );
  BoxDecoration get filterBar => BoxDecoration(
    color: colors.surface.withValues(alpha: .9),
    borderRadius: _radii.borderMd,
    border: Border.all(color: colors.borderSubtle, width: _hairline),
  );

  /// Section in the filter bar, filled with the accent when it is shown.
  BoxDecoration filterButton({required bool active}) => BoxDecoration(
    color: active ? colors.accent : null,
    borderRadius: _radii.borderSm,
  );

  /// Darkening over a cover: dense at the bottom, light in the middle.
  BoxDecoration get coverScrim => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      stops: const [0, .5, 1],
      colors: [
        colors.coverScrimBottom,
        colors.coverScrimMiddle,
        colors.coverScrimTop,
      ],
    ),
  );

  /// Veil over the tiles around the selected one, which show at 88 %.
  BoxDecoration tileVeil(double radius, {required bool selected}) =>
      BoxDecoration(
        color: selected ? null : colors.background.withValues(alpha: .12),
        borderRadius: tileBorder(radius),
      );

  /// Under the centred stage, and around the last-launch line at its bottom.
  double get stageBottomPadding => 8 * _px;
  double get lastLaunchBottom => 16 * _px;
  double get lastLaunchRoom => 76 * _px;

  /// Last-launch line.
  TextStyle get lastLaunch =>
      TextStyle(color: colors.textSubtle, fontSize: statusSize, height: 1.5);

  /// Card standing in for the tiles when there are none.
  double get emptyCardHeight => 176 * _px;
  EdgeInsets get emptyCardMargin => EdgeInsets.symmetric(horizontal: 32 * _px);
  BoxDecoration get emptyCard => BoxDecoration(
    color: colors.surface.withValues(alpha: .7),
    borderRadius: _radii.borderLg,
    border: Border.all(color: colors.borderSubtle, width: _hairline),
  );

  /// Shadow under the selected tile.
  BoxDecoration tileShadow(double radius, {required bool selected}) =>
      BoxDecoration(
        borderRadius: tileBorder(radius),
        boxShadow: [
          if (selected)
            BoxShadow(
              color: colors.shadow.withValues(alpha: .55),
              blurRadius: 40 * _px,
              offset: Offset(0, 18 * _px),
            ),
        ],
      );

  /// Wash of the accent at the top of the screen.
  BoxDecoration get ambientWash => BoxDecoration(
    gradient: RadialGradient(
      center: Alignment.topCenter,
      radius: 1,
      transform: const _TopEllipse(.65, .45),
      colors: [
        colors.accentSoft.withValues(alpha: colors.accentSoft.a * .45),
        colors.accentSoft.withValues(alpha: 0),
      ],
    ),
  );

  // --- Tile tokens (fractions of the tile height unless stated) -------------

  /// Inner margin of a tile (badge, star, session indicator offsets).
  double tileInset(double height) => height * .045;

  /// Padding of the folder preview grid, from its gap.
  double folderGridPadding(double gap) => gap * 1.6;

  /// Folder icon size.
  double folderIconSize(double height) => height * .36;

  /// Favourite star size.
  double favoriteStarSize(double height) => height * .11;

  /// Badge pill padding.
  EdgeInsets badgePadding(double size) =>
      EdgeInsets.symmetric(horizontal: size * .5, vertical: size * .25);

  /// Session indicator padding, icon size and icon/label gap.
  EdgeInsets sessionPadding(double size) =>
      EdgeInsets.symmetric(horizontal: size * .6, vertical: size * .35);
  double sessionIconSize(double size) => size * 1.3;
  double sessionIconGap(double size) => size * .35;

  /// Favourite star padding.
  double favoriteStarPadding(double size) => size * .22;

  /// Gap between the cells of the folder preview.
  double folderGap(double height) => height * .035;

  /// Space between the folder glyph and its count pill.
  double folderGlyphGap(double height) => height * .05;

  /// Horizontal margin of the placeholder cover caption.
  double coverCaptionInset(double height) => height * .06;

  /// Bottom offset of the placeholder cover caption. It always clears the
  /// badge pill zone (1.5x the badge font) so neighbouring covers share one
  /// baseline whether or not they carry a badge.
  double coverCaptionBottom(double height) =>
      tileInset(height) + badgeSize * 1.5 + height * .03;

  /// Placeholder cover: neutral dark slate gradient with subtle hairline border
  /// (handoff: replaces bright rainbow HSV gradients).
  BoxDecoration placeholderCoverFor(String title) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [colors.coverFallbackTop, colors.coverFallbackBottom],
    ),
    border: Border.all(color: colors.borderSubtle, width: unit.clamp(1.0, 2.0)),
  );

  // --- Dock -----------------------------------------------------------------

  final double dockIconFraction = 18 / 44;
  double get dockLabelGap => 6 * _px;

  /// Small notification dot on a dock button (e.g. update available).
  double get dockBadgeSize => (12 * unit).clamp(8.0, 18.0);
  double get dockBadgeInset => (4 * unit).clamp(2.0, 8.0);

  /// Round dock button.
  BoxDecoration get dockDisc => BoxDecoration(
    shape: BoxShape.circle,
    color: colors.surface,
    border: Border.all(
      color: colors.onSurface.withValues(alpha: .09),
      width: _hairline,
    ),
  );

  /// Accent notification badge over a dock disc.
  BoxDecoration get dockBadge => BoxDecoration(
    shape: BoxShape.circle,
    color: colors.accent,
    border: Border.all(
      color: colors.background,
      width: (2 * unit).clamp(1.5, 3.0),
    ),
  );
}

/// Stretches a unit radial gradient into an ellipse centred on the top edge,
/// as fractions of the box.
class _TopEllipse extends GradientTransform {
  const _TopEllipse(this.width, this.height);

  final double width;
  final double height;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    // A radial gradient of radius 1 is a circle of the shortest side.
    final side = bounds.shortestSide;
    final (dx, dy) = (bounds.center.dx, bounds.top);
    return Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(
        bounds.width * width / side,
        bounds.height * height / side,
        1,
        1,
      )
      ..translateByDouble(-dx, -dy, 0, 1);
  }
}
