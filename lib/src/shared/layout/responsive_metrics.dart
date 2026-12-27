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

  /// Open-folder grid: at least `grid_columns` columns, always from margin to
  /// margin ([rowStart]), in the centre band plus the dock's place (the dock is
  /// hidden there). Tiles keep the configured aspect ratio: [gridTileHeight]
  /// follows [gridTileWidth]. When they shrink to fit the height, the room
  /// freed on the side takes more columns.
  final int gridColumns;
  final double gridTileWidth;
  final double gridTileHeight;

  /// Horizontal space between grid columns: [gridGap], widened so that the grid
  /// spans the row from margin to margin.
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
  static const double _pxDockButton = 55;
  static const double _pxDockGap = 15;
  static const double _pxFooter = 40;
  // Least room shared above the title, between the row and the dock, and under
  // it, where the name of the focused button hangs.
  static const double _pxStageClearance = 72;
  static const int _minRowColumns = 3;
  static const int _maxRowColumns = 5;
  // Smallest scale a grid tile accepts to fit one more row, and a second one:
  // a single row leaves the emptiest screen.
  static const double _minGridShrink = 0.8;
  static const double _minGridShrinkToTwo = 0.6;
  // Widest column gap, in row gaps, before the grid takes one more column.
  static const double _maxGridGapRatio = 2;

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
      centerHeight - titleBandHeight - _pxStageClearance * px - dockHeight,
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
    // One more whole row when the tiles stay large enough: better than a band
    // of empty space under the last row, which looks like a cut grid.
    final denser = (gridRoom + gridGap) / (gridVisibleRows + 1) - gridGap;
    final least = gridVisibleRows == 1 ? _minGridShrinkToTwo : _minGridShrink;
    if (gridTileHeight > 0 && denser >= gridTileHeight * least) {
      gridVisibleRows += 1;
      gridTileHeight = denser;
      gridTileWidth = gridTileHeight * tileAspectRatio;
    }
    // Margin to margin: as many columns as the tiles leave room for, the rest
    // spread between them. When that would open wide gaps, one more column of
    // slightly smaller tiles closes them.
    var gridFitted = columns;
    var gridColumnGap = gridGap;
    if (gridTileWidth > 0 && columns > 1) {
      double gapFor(int count) =>
          (gridAvailable - count * gridTileWidth) / (count - 1);
      gridFitted = math.max(
        columns,
        ((gridAvailable + gridGap) / (gridTileWidth + gridGap) + 1e-6).floor(),
      );
      gridColumnGap = gapFor(gridFitted);
      final narrower = widthFor(gridFitted + 1, gridAvailable);
      if (gridColumnGap > _maxGridGapRatio * gridGap &&
          narrower >= gridTileWidth * _minGridShrink) {
        gridFitted += 1;
        gridTileWidth = narrower;
        gridTileHeight = gridTileWidth / tileAspectRatio;
        gridColumnGap = gridGap;
      }
    }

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
      gridColumns: gridFitted,
      gridTileWidth: gridTileWidth,
      gridTileHeight: gridTileHeight,
      gridColumnGap: gridColumnGap,
      gridVisibleRows: gridVisibleRows,
      titleGap: _pxTitleGap * px,
      gridGap: gridGap,
      gridRowInset: gridRowInset,
      dockButtonSize: _pxDockButton * px,
      dockGap: _pxDockGap * px,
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
