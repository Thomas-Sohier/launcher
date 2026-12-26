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
  static const double _defaultCornerRadius = 0.012;
  // Minimum rounded-xl corner radius matching the console cover aesthetic.
  static const double _consoleCornerRadius = 0.042;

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
    required this.gridColumns,
    required this.gridTileWidth,
    required this.gridTileHeight,
    required this.gridStart,
    required this.gridColumnGap,
    required this.gridVisibleRows,
    required this.titleGap,
    required this.gridGap,
    required this.gridRowInset,
    required this.dockButtonSize,
    required this.dockGap,
    required this.centerHeight,
  });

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

  /// Distance from the left edge to the first tile, kept on the right too:
  /// equal to [safeInset] so cards line up with the bars above and below.
  final double rowStart;

  /// Open-folder grid: [gridColumns] columns (`grid_columns`) between the
  /// row's margins, in the centre band plus the dock's place (the dock is
  /// hidden there). Tiles keep the configured aspect ratio: [gridTileHeight]
  /// follows [gridTileWidth]. When a tile would be taller than the band (few
  /// columns on a wide screen) it shrinks to fit and the grid is centred
  /// from [gridStart].
  final int gridColumns;
  final double gridTileWidth;
  final double gridTileHeight;

  /// Left edge of the first grid column.
  final double gridStart;

  /// Horizontal space between grid columns: [gridGap], widened when the tiles
  /// had to shrink a little (one more row) so the grid still spans the row
  /// from margin to margin, flush with the bars.
  final double gridColumnGap;

  /// Rows of the grid fully visible at once; the grid scrolls by rows past
  /// them. At least one.
  final int gridVisibleRows;

  /// Height of the grid viewport: [gridVisibleRows] whole rows and the inset
  /// around them, so no cut row reaches the footer.
  double get gridViewportHeight =>
      2 * gridRowInset + gridVisibleRows * (gridTileHeight + gridGap) - gridGap;

  /// Space between the selected title and the top of its tile.
  final double titleGap;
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

  // --- Constantes de référence 1080p -----------------------------------------
  static const double _refUsableH = 1080 - 2 * 54; // 972
  static const double _refStatusBar = 72;
  static const double _refAvatar = 48;
  // Two lines of the selected title plus [_refTitleGap].
  static const double _refTitleBand = 76;
  static const double _refTitleGap = 16;
  static const double _refTile = 340;
  static const double _refDock = 128;
  static const double _refDockButton = 74;
  static const double _refDockGap = 20;
  static const double _refFooter = 64;
  // Below the row, so the focus frame never touches the dock when a large
  // interface size leaves the tiles no slack.
  static const double _refRowClearance = 28;
  static const double _tileGapFraction = 0.0625;
  static const double _maxTileWidthFraction = 0.62;
  // Smallest scale a grid tile accepts to fit one more row.
  static const double _minGridShrink = 0.85;

  factory ResponsiveMetrics.of(
    Size size, {
    double overscanFraction = _defaultOverscan,
    double tileAspectRatio = _defaultTileAspectRatio,
    double cornerRadiusFraction = _defaultCornerRadius,
    double uiScale = 1.0,
    int gridColumns = 5,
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

    // The grid spreads [gridColumns] tiles between the row's margins, in the
    // centre band plus the dock's place; the inset keeps the focus frame off
    // the clip edge.
    // Flush with the status bar and footer content (same inset).
    final rowStart = safeInset;
    final columns = math.max(1, gridColumns);
    final gridGap = tileHeight * _tileGapFraction;
    final gridRowInset = gridGap * .5;
    final gridAvailable = math.max(0.0, w - 2 * rowStart);
    final gridRoom = math.max(
      0.0,
      centerHeight +
          dockHeight -
          titleBandHeight -
          2 * gridRowInset -
          _refRowClearance * scale,
    );
    var gridTileWidth = math.max(
      0.0,
      (gridAvailable - gridGap * (columns - 1)) / columns,
    );
    var gridTileHeight = gridTileWidth / tileAspectRatio;
    if (gridTileHeight > gridRoom) {
      gridTileHeight = gridRoom;
      gridTileWidth = gridTileHeight * tileAspectRatio;
    }
    var gridVisibleRows = gridTileHeight <= 0
        ? 1
        : math.max(
            1,
            ((gridRoom + gridGap) / (gridTileHeight + gridGap) + 1e-6).floor(),
          );
    // One more row when it only costs the tiles a little of their size:
    // better than a band of empty space under the last row.
    final denser = (gridRoom + gridGap) / (gridVisibleRows + 1) - gridGap;
    if (gridTileHeight > 0 && denser >= gridTileHeight * _minGridShrink) {
      gridVisibleRows += 1;
      gridTileHeight = denser;
      gridTileWidth = gridTileHeight * tileAspectRatio;
    }
    // Margin to margin when the slack is small (wider column gaps), centred
    // when it is not (few columns capped by the height on a wide screen).
    final slack = gridAvailable - columns * gridTileWidth;
    final justified = columns > 1 ? slack / (columns - 1) : gridGap;
    final gridColumnGap = columns > 1 && justified <= 3 * gridGap
        ? justified
        : gridGap;
    final gridWidth = columns * gridTileWidth + (columns - 1) * gridColumnGap;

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
      tileRadius:
          tileHeight * math.max(cornerRadiusFraction, _consoleCornerRadius),
      rowStart: rowStart,
      gridColumns: columns,
      gridTileWidth: gridTileWidth,
      gridTileHeight: gridTileHeight,
      gridStart: rowStart + (gridAvailable - gridWidth) / 2,
      gridColumnGap: gridColumnGap,
      gridVisibleRows: gridVisibleRows,
      titleGap: _refTitleGap * scale,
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
          gridColumns == other.gridColumns &&
          gridTileWidth == other.gridTileWidth &&
          gridTileHeight == other.gridTileHeight;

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
    gridColumns,
    gridTileWidth,
    gridTileHeight,
  );
}
