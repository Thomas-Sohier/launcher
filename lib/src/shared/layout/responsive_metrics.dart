// Layer 5 — responsive geometry of the home screen.
//
// Proportions follow the console home menu, expressed at a 1080p reference
// and scaled with the usable height: status bar · selected title · one row of
// square tiles anchored on the left · round dock buttons · footer hints.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

// --- Domain Model -----------------------------------------------------------

@immutable
class ResponsiveMetrics {
  // Constantes de design console (§5.3)
  static const double _defaultOverscan =
      0.05; // 5% de safe area TV (54px en 1080p)
  static const double _defaultTileAspectRatio = 1; // Jaquettes carrées
  static const double _defaultCornerRadius = 0.012; // Coins presque vifs

  const ResponsiveMetrics._({
    required this.screen,
    required this.scale,
    required this.safeInset,
    required this.statusBarHeight,
    required this.avatarSize,
    required this.titleBandHeight,
    required this.dockHeight,
    required this.footerHeight,
    required this.tileSize,
    required this.tileHeight,
    required this.tileGap,
    required this.tileRadius,
    required this.rowStart,
    required this.gridTileSize,
    required double gridTargetHeight,
    required this.gridGap,
    required this.gridRowInset,
    required this.dockButtonSize,
    required this.dockGap,
    required this.centerHeight,
  }) : _gridTargetHeight = gridTargetHeight;

  final Size screen;

  /// Responsive unit: 1.0 at the 1080p reference.
  final double scale;
  final double safeInset;
  final double statusBarHeight;
  final double avatarSize;

  /// Band above the tiles holding the selected application's name.
  final double titleBandHeight;
  final double dockHeight;

  /// Divider + controller hints, reaching the bottom edge of the screen.
  final double footerHeight;
  final double centerHeight;

  /// Tile width (equal to [tileHeight] for the default square artwork).
  final double tileSize;
  final double tileHeight;
  final double tileGap;
  final double tileRadius;

  /// Distance from the left edge to the first tile, kept on the right too.
  final double rowStart;

  /// Open-folder grid: [gridRows] rows of smaller tiles share the centre band
  /// and the dock's place (the dock is hidden there). [gridTileSize] is the
  /// largest width that keeps three rows in that band; [gridTileWidth] is what
  /// the tiles really get, shrunk so a whole number of columns fills the width
  /// between the margins, and [gridTileHeight] follows it so the tiles keep
  /// the configured aspect ratio (the artwork is never cropped more than in
  /// the row).
  final double gridTileSize;
  final double _gridTargetHeight;
  final double gridGap;

  /// Breathing room around the grid so the focus frame is not clipped by the
  /// scrolling viewport.
  final double gridRowInset;
  final double dockButtonSize;
  final double dockGap;

  /// Number of tiles fully visible before the row scrolls.
  int get visibleTiles => math.max(
    1,
    ((screen.width - 2 * rowStart + tileGap) / (tileSize + tileGap) + 1e-6)
        .floor(),
  );

  /// Columns of the open-folder grid and the width of its tiles for a row of
  /// [available] width: the fewest columns whose tiles are at most [tile]
  /// wide (never zero), shrunk so the row ends exactly at the right margin.
  /// A tile is thus between `tile × columns / (columns + 1)` and [tile] wide,
  /// or the whole row when [tile] is wider than it. Shrinking, not stretching:
  /// the height follows the width, and a taller tile would push the third row
  /// out of the band.
  static ({int columns, double width}) fitGrid({
    required double available,
    required double tile,
    required double gap,
  }) {
    final columns = math.max(
      1,
      ((available + gap) / (tile + gap) - 1e-6).ceil(),
    );
    return (
      columns: columns,
      width: (available - gap * (columns - 1)) / columns,
    );
  }

  ({int columns, double width}) get _grid => fitGrid(
    available: screen.width - 2 * rowStart,
    tile: gridTileSize,
    gap: gridGap,
  );

  /// Columns of the open-folder grid, published to the focus by the layout.
  int get gridColumns => _grid.columns;

  /// Width of a grid tile: [gridTileSize] shrunk to fill the row.
  double get gridTileWidth => _grid.width;

  /// Height of a grid tile: [gridTileWidth] over the tile aspect ratio.
  double get gridTileHeight => gridTileSize <= 0
      ? _gridTargetHeight
      : gridTileWidth * _gridTargetHeight / gridTileSize;

  /// Rows of a full folder grid; a smaller folder shows fewer, from the top.
  static const int gridRows = 3;

  // --- Constantes de référence 1080p -----------------------------------------
  static const double _refUsableH = 1080 - 2 * 54; // 972
  static const double _refStatusBar = 96;
  static const double _refAvatar = 64;
  static const double _refTitleBand = 58;
  static const double _refTile = 384;
  static const double _refRowStart = 154;
  static const double _refDock = 176;
  static const double _refDockButton = 112;
  static const double _refDockGap = 28;
  static const double _refFooter = 104;
  // Below the row, so the focus frame never touches the dock when a large
  // interface size leaves the tiles no slack.
  static const double _refRowClearance = 28;
  static const double _tileGapFraction = 0.0625;
  static const double _maxTileWidthFraction = 0.62;

  factory ResponsiveMetrics.of(
    Size size, {
    double overscanFraction = _defaultOverscan,
    double tileAspectRatio = _defaultTileAspectRatio,
    double cornerRadiusFraction = _defaultCornerRadius,
    double uiScale = 1.0,
  }) {
    final w = size.width;
    final h = size.height;

    final safeInset = (math.min(w, h) * overscanFraction)
        .clamp(8.0, 96.0)
        .toDouble();
    final usableH = h - 2 * safeInset;
    final scale = (usableH / _refUsableH * uiScale).clamp(0.5, 3.0).toDouble();

    final statusBarHeight = _refStatusBar * scale;
    final titleBandHeight = _refTitleBand * scale;
    final dockHeight = _refDock * scale;
    final footerHeight = _refFooter * scale;
    final centerHeight = math.max(
      0.0,
      h - safeInset - statusBarHeight - dockHeight - footerHeight,
    );

    // The tile is sized from the height so every resolution keeps the same
    // rhythm; very narrow screens shrink it to leave room for a neighbour.
    var tileHeight = math.min(
      _refTile * scale,
      centerHeight - titleBandHeight - _refRowClearance * scale,
    );
    tileHeight = math.max(tileHeight, 0.0);
    var tileWidth = tileHeight * tileAspectRatio;
    final maxTileWidth = (w - 2 * safeInset) * _maxTileWidthFraction;
    if (tileWidth > maxTileWidth) {
      tileWidth = maxTileWidth;
      tileHeight = tileWidth / tileAspectRatio;
    }

    // The grid divides the centre band, plus the dock's place, into rows; the
    // inset keeps the focus frame off the clip edge.
    final gridGap = tileHeight * _tileGapFraction;
    final gridRowInset = gridGap * .5;
    final gridRoom =
        centerHeight +
        dockHeight -
        titleBandHeight -
        2 * gridRowInset -
        gridGap * (gridRows - 1);
    var gridTileHeight = math.max(gridRoom / gridRows, 0.0);
    var gridTileWidth = gridTileHeight * tileAspectRatio;
    if (gridTileWidth > maxTileWidth) {
      gridTileWidth = maxTileWidth;
      gridTileHeight = gridTileWidth / tileAspectRatio;
    }

    return ResponsiveMetrics._(
      screen: size,
      scale: scale,
      safeInset: safeInset,
      statusBarHeight: statusBarHeight,
      avatarSize: _refAvatar * scale,
      titleBandHeight: titleBandHeight,
      dockHeight: dockHeight,
      footerHeight: footerHeight,
      centerHeight: centerHeight,
      tileSize: tileWidth,
      tileHeight: tileHeight,
      tileGap: tileHeight * _tileGapFraction,
      tileRadius: tileHeight * cornerRadiusFraction,
      rowStart: math.max(safeInset, _refRowStart * scale),
      gridTileSize: gridTileWidth,
      gridTargetHeight: gridTileHeight,
      gridGap: gridGap,
      gridRowInset: gridRowInset,
      dockButtonSize: _refDockButton * scale,
      dockGap: _refDockGap * scale,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResponsiveMetrics &&
          runtimeType == other.runtimeType &&
          screen == other.screen &&
          scale == other.scale &&
          safeInset == other.safeInset &&
          dockHeight == other.dockHeight &&
          dockButtonSize == other.dockButtonSize &&
          tileSize == other.tileSize &&
          tileHeight == other.tileHeight &&
          tileRadius == other.tileRadius &&
          gridTileSize == other.gridTileSize &&
          _gridTargetHeight == other._gridTargetHeight;

  @override
  int get hashCode => Object.hash(
    screen,
    scale,
    safeInset,
    dockHeight,
    dockButtonSize,
    tileSize,
    tileHeight,
    tileRadius,
    gridTileSize,
    _gridTargetHeight,
  );
}
