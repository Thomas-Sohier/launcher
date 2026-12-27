// Layer 5 — responsive geometry of the home screen.
//
// Every dimension is read on the 1280x720 mock-up and multiplied by one pixel
// of it at this screen's unit (`mockupPixel * screenUnit`), so 16:9 and 16:10
// keep the same proportions: top bar · title band · one row of tiles from
// margin to margin · round dock buttons · footer hints.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/launcher_ui.dart' show mockupPixel, screenUnit;

// --- Domain Model -----------------------------------------------------------

@immutable
class ResponsiveMetrics {
  static const double _defaultOverscan = 0.05;
  static const double _defaultTileAspectRatio = 1; // Jaquettes carrées
  static const double _defaultCornerRadius = 0.012;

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
    required this.rowColumns,
    required this.footerInset,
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
    required this.dockTopGap,
    required this.centerHeight,
  });

  final Size screen;

  /// Responsive unit: 1.0 at the 1080p reference.
  final double scale;

  /// Side margin of the top bar, from `overscan_safe_area_fraction`: the
  /// mock-up's 28 px at the default 5 %.
  final double safeInset;

  /// Side margin of the footer.
  final double footerInset;
  final double statusBarHeight;
  final double avatarSize;

  /// Band above the tiles holding the selected application's name.
  final double titleBandHeight;
  final double dockHeight;

  /// Divider + controller hints, reaching the bottom edge of the screen.
  final double footerHeight;

  /// The stage between the top bar and the footer.
  final double centerHeight;

  /// Tile width (equal to [tileHeight] for the default square artwork).
  final double tileSize;
  final double tileHeight;
  final double tileGap;
  final double tileRadius;

  /// Distance from the left edge to the first tile, kept on the right too.
  final double rowStart;

  /// Tiles the home row shows between its margins: `grid_columns` held between
  /// 3 and 5 on a 16:9 or 16:10 screen, more on a wider one.
  final int rowColumns;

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

  /// Space between the row and the dock.
  final double dockTopGap;

  /// Number of tiles fully visible before the row scrolls.
  int get visibleTiles => math.max(
    1,
    ((screen.width - 2 * rowStart + tileGap) / (tileSize + tileGap) + 1e-6)
        .floor(),
  );

  // --- Pixels de la maquette 1280x720 ---------------------------------------
  static const double _pxStatusBar = 56;
  static const double _pxAvatar = 36;
  static const double _pxSafeInset = 28;
  static const double _pxFooterInset = 24;
  static const double _pxRowStart = 32;
  // One line of the title (33) and the gap under it.
  static const double _pxTitleLine = 33;
  static const double _pxTitleGap = 16;
  static const double _pxTileGap = 16;
  static const double _pxTileRadius = 12;
  static const double _pxDockTop = 28;
  static const double _pxDockButton = 44;
  static const double _pxDockGap = 12;
  static const double _pxFooter = 40;
  // Kept free around the stage: the name hanging under the focused dock button
  // and the focus frame above the title.
  static const double _pxStageClearance = 40;
  static const int _minRowColumns = 3;
  static const int _maxRowColumns = 5;
  // Smallest scale a grid tile accepts to fit one more row.
  static const double _minGridShrink = 0.85;

  factory ResponsiveMetrics.of(
    Size size, {
    double overscanFraction = _defaultOverscan,
    double tileAspectRatio = _defaultTileAspectRatio,
    double cornerRadiusFraction = _defaultCornerRadius,
    double uiScale = 1.0,
    int gridColumns = 4,
  }) {
    final w = size.width;
    final h = size.height;

    final scale = screenUnit(size, uiScale);
    final px = mockupPixel * scale;

    final safeInset = (_pxSafeInset * px * overscanFraction / _defaultOverscan)
        .clamp(8.0, 96.0)
        .toDouble();
    final marginScale = safeInset / _pxSafeInset;
    final statusBarHeight = _pxStatusBar * px;
    final titleBandHeight = (_pxTitleLine + _pxTitleGap) * px;
    final dockHeight = _pxDockButton * px;
    final footerHeight = _pxFooter * px;
    final centerHeight = math.max(0.0, h - statusBarHeight - footerHeight);

    // The row runs from margin to margin. The mock-up's column count is that of
    // a 16:9 screen; a wider one shows more tiles of about the same size.
    final rowStart = _pxRowStart * marginScale;
    final tileGap = _pxTileGap * px;
    final rowWidth = math.max(0.0, w - 2 * rowStart);
    final columns = math.max(1, gridColumns);
    final wanted = columns.clamp(_minRowColumns, _maxRowColumns);
    double widthFor(int count, double room) =>
        math.max(0.0, (room - tileGap * (count - 1)) / count);
    final reference = widthFor(
      wanted,
      math.max(0.0, math.min(w, h * 16 / 9) - 2 * rowStart),
    );
    final rowColumns = math.max(
      wanted,
      ((rowWidth + tileGap) / (reference + tileGap) + 1e-6).floor(),
    );
    var tileWidth = widthFor(rowColumns, rowWidth);
    var tileHeight = tileWidth / tileAspectRatio;
    final tileRoom = math.max(
      0.0,
      centerHeight -
          titleBandHeight -
          (_pxDockTop + _pxStageClearance) * px -
          dockHeight,
    );
    if (tileHeight > tileRoom) {
      tileHeight = tileRoom;
      tileWidth = tileHeight * tileAspectRatio;
    }

    // The grid spreads [gridColumns] tiles between the row's margins, over the
    // whole stage; the inset keeps the focus frame off the clip edge.
    final gridGap = tileGap;
    final gridRowInset = gridGap * .5;
    final gridAvailable = rowWidth;
    final gridRoom = math.max(
      0.0,
      centerHeight - titleBandHeight - 2 * gridRowInset - gridGap,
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
      avatarSize: _pxAvatar * px,
      titleBandHeight: titleBandHeight,
      dockHeight: dockHeight,
      footerHeight: footerHeight,
      centerHeight: centerHeight,
      tileSize: tileWidth,
      tileHeight: tileHeight,
      tileGap: tileGap,
      tileRadius: math.max(
        _pxTileRadius * px,
        tileHeight * cornerRadiusFraction,
      ),
      rowStart: rowStart,
      rowColumns: rowColumns,
      footerInset: _pxFooterInset * marginScale,
      gridColumns: columns,
      gridTileWidth: gridTileWidth,
      gridTileHeight: gridTileHeight,
      gridStart: rowStart + (gridAvailable - gridWidth) / 2,
      gridColumnGap: gridColumnGap,
      gridVisibleRows: gridVisibleRows,
      titleGap: _pxTitleGap * px,
      gridGap: gridGap,
      gridRowInset: gridRowInset,
      dockButtonSize: _pxDockButton * px,
      dockGap: _pxDockGap * px,
      dockTopGap: _pxDockTop * px,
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
