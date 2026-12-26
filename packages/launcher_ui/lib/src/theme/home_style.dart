// Styles of the home screen: tiles, dock, status bar, footer.
//
// The geometry of the home (tile size, gaps, rows) is layout and stays in
// ResponsiveMetrics; what is styling — text, badges, avatar, dock discs — is
// here. Home fonts keep a legibility floor (`max(floor, size × unit)`), which
// is why they are not simple multiples of the shared text roles.

import 'dart:math' as math;

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class HomeStyle {
  const HomeStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  // --- Sizes (also the unit of the icons laid out next to the text) --------

  /// Selected tile's name.
  double get titleSize => math.max(18, 32 * unit);

  /// Detail after the selected tile's name.
  double get subtitleSize => math.max(14, 20 * unit);

  /// Status bar, footer and last-launch line.
  double get statusSize => math.max(16, 24 * unit);

  /// Pills on the tiles.
  double get badgeSize => math.max(12, 18 * unit);
  double get dockLabelSize => math.max(15, 22 * unit);

  // --- Text -----------------------------------------------------------------

  /// Name of the selected tile, above the row.
  TextStyle get selectedTitle => TextStyle(
    color: colors.accent,
    fontSize: titleSize,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4 * unit,
    height: 1.15,
  );

  /// Detail (subtitle, application count) after [selectedTitle].
  TextStyle get selectedSubtitle => TextStyle(
    color: colors.muted,
    fontSize: subtitleSize,
    fontWeight: FontWeight.w500,
  );

  /// "No apps configured".
  TextStyle get emptyRow => TextStyle(color: colors.muted, fontSize: titleSize);

  /// Clock, date: tabular figures, so the text does not shift every minute.
  TextStyle get status => TextStyle(
    color: colors.onSurface,
    fontSize: statusSize,
    fontWeight: FontWeight.w700,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// Name of the focused dock button.
  TextStyle get dockLabel => TextStyle(
    color: colors.accent,
    fontSize: dockLabelSize,
    fontWeight: FontWeight.w700,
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
  TextStyle pillText(double fontSize, {double letterSpacing = 0}) => TextStyle(
    color: colors.onArtwork,
    fontSize: fontSize,
    fontWeight: FontWeight.w800,
    letterSpacing: letterSpacing,
    height: 1,
  );

  /// Initial inside the profile picture, [size] wide.
  TextStyle avatarInitial(double size) => TextStyle(
    color: colors.onArtwork,
    fontSize: size * .5,
    fontWeight: FontWeight.w800,
    height: 1,
  );

  // --- Surfaces -------------------------------------------------------------

  /// Rounded clip of a tile of corner [radius] (layout: from the tile size).
  BorderRadius tileBorder(double radius) => BorderRadius.circular(radius);

  /// Subtle hairline border framing every tile cover against the dark canvas.
  BoxDecoration tileOutline(double radius) => BoxDecoration(
    borderRadius: tileBorder(radius),
    border: Border.all(
      color: colors.borderHairline,
      width: unit.clamp(1.0, 2.0),
    ),
  );

  /// Rounded clip of a thumbnail inside a folder tile.
  BorderRadius folderCellBorder(double tileHeight) =>
      BorderRadius.circular(tileHeight * .02);

  /// Empty cell of a folder tile.
  BoxDecoration folderCell(double tileHeight) => BoxDecoration(
    color: colors.surface,
    borderRadius: folderCellBorder(tileHeight),
  );

  /// Generated cover of an application without artwork.
  BoxDecoration placeholderCover(Color top, Color bottom) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [top, bottom],
    ),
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

  /// Round profile picture on the colour [base], [size] wide: light gradient
  /// and a subtle crisp ring.
  BoxDecoration avatar(Color base, double size) => BoxDecoration(
    shape: BoxShape.circle,
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color.lerp(base, colors.onArtwork, .14)!, base],
    ),
    border: Border.all(
      color: colors.onArtwork.withValues(alpha: .28),
      width: (size * .035).clamp(1.0, 2.5),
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

  final double dockIconFraction = .44;
  double get dockLabelGap => 14 * unit;

  /// Small notification dot on a dock button (e.g. update available).
  double get dockBadgeSize => (12 * unit).clamp(8.0, 18.0);
  double get dockBadgeInset => (4 * unit).clamp(2.0, 8.0);

  /// Round dock button.
  BoxDecoration get dockDisc => BoxDecoration(
    shape: BoxShape.circle,
    color: colors.surface,
    border: Border.all(color: colors.borderSubtle, width: unit.clamp(1.0, 2.0)),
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

  // --- Footer ---------------------------------------------------------------

  /// Rule above the footer hints.
  double get footerRule => (unit * 1.5).clamp(1.0, 3.0);
}
