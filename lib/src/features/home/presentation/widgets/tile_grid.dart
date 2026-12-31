// Layer 5 — the open-folder grid (§5.1).
//
// Entering a folder switches the home tiles from the console row to a grid of
// smaller tiles: at least `grid_columns` columns from margin to margin, as many
// rows as fit the height (the dock is hidden). The selected title stays in the band above
// and the grid scrolls by whole rows when the
// selection leaves the visible ones.

import 'dart:math' as math;

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/features/home/application/launch_origin_tracker.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_cache.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_title_band.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';

class TileGrid extends StatefulWidget {
  const TileGrid({
    super.key,
    required this.entries,
    required this.selectedIndex,
    required this.metrics,
    required this.focused,
    this.favorites = const {},
    this.sessionId,
    this.emptyMessage,
    this.played,
    this.metadata,
    this.originTracker,
  });

  final List<CatalogNode> entries;
  final int selectedIndex;
  final ResponsiveMetrics metrics;
  final bool focused;

  /// Ids pinned into the favourites row: those tiles wear a star.
  final Set<String> favorites;

  /// Id of the session kept at the launcher: its tile wears the indicator.
  final String? sessionId;

  /// Shown when [entries] is empty (e.g. a search matching nothing).
  final String? emptyMessage;

  /// Time played with the selected application (`42 h`).
  final String? played;
  final GameMetadata? metadata;
  final LaunchOriginTracker? originTracker;

  @override
  State<TileGrid> createState() => _TileGridState();
}

class _TileGridState extends State<TileGrid> {
  final _tiles = TileCache();

  /// First visible row; only moves when the selection would leave the screen.
  var _firstRow = 0;

  @override
  void didUpdateWidget(covariant TileGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entries, widget.entries)) {
      _firstRow = 0;
      _tiles.clear();
    }
  }

  int _firstVisibleRow(int selectedRow, int rowCount, int visibleRows) {
    var first = _firstRow;
    if (selectedRow < first) first = selectedRow;
    if (selectedRow > first + visibleRows - 1) {
      first = selectedRow - visibleRows + 1;
    }
    return first.clamp(0, math.max(0, rowCount - visibleRows));
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;
    final entries = widget.entries;
    if (entries.isEmpty) return NoAppsMessage(message: widget.emptyMessage);

    final columns = m.gridColumns;
    final rowCount = (entries.length + columns - 1) ~/ columns;
    final visibleRows = math.min(m.gridVisibleRows, rowCount);
    final selected = widget.selectedIndex.clamp(0, entries.length - 1);
    _firstRow = _firstVisibleRow(selected ~/ columns, rowCount, visibleRows);

    final tileWidth = m.gridTileWidth;
    final stepX = tileWidth + m.gridColumnGap;
    final stepY = m.gridTileHeight + m.gridGap;
    // Rows are laid out from a small inset so the focus frame of the first and
    // last visible rows is not sliced by the scrolling viewport.
    final top = m.gridRowInset - _firstRow * stepY;
    final lastRow = math.min(rowCount - 1, _firstRow + visibleRows);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TileTitleBand(
          node: entries[selected],
          leftInset: m.rowStart,
          rightInset: m.rowStart,
          height: m.titleBandHeight,
          gap: m.titleGap,
          visible: widget.focused,
          isFavorite: widget.favorites.contains(entries[selected].id),
          played: widget.played,
          metadata: widget.metadata,
        ),
        Expanded(
          // Whole rows only: the viewport stops below the last visible one,
          // clear of the footer.
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: m.gridViewportHeight,
              // Touch: rows move under a transform, so the grid finds the tile
              // under the finger itself; a vertical swipe walks it row by row.
              child: _GridTouch(
                originX: m.rowStart,
                originY: top,
                stepX: stepX,
                stepY: stepY,
                tileWidth: tileWidth,
                tileHeight: m.gridTileHeight,
                columns: columns,
                count: entries.length,
                child: ClipRect(
                  clipper: _VerticalGridClip(m.gridRowInset),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: top, end: top),
                    duration: context.motion.medium,
                    curve: context.motion.standard,
                    builder: (context, offset, child) => Transform.translate(
                      offset: Offset(0, offset),
                      child: child,
                    ),
                    // Prebuilt child: the tiles are not rebuilt on animation ticks.
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // The selected tile last: it paints above its
                        // neighbours.
                        for (final i in [
                          for (var row = _firstRow; row <= lastRow; row++)
                            for (var col = 0; col < columns; col++)
                              if (row * columns + col != selected &&
                                  row * columns + col < entries.length)
                                row * columns + col,
                          if (selected ~/ columns >= _firstRow &&
                              selected ~/ columns <= lastRow)
                            selected,
                        ])
                          _positioned(
                            i,
                            column: i % columns,
                            row: i ~/ columns,
                            stepX: stepX,
                            stepY: stepY,
                            tileWidth: tileWidth,
                            selected: i == selected,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _positioned(
    int index, {
    required int column,
    required int row,
    required double stepX,
    required double stepY,
    required double tileWidth,
    required bool selected,
  }) {
    final m = widget.metrics;
    final entry = widget.entries[index];
    return _tiles.positioned(
      entry: entry,
      left: m.rowStart + column * stepX,
      top: row * stepY,
      width: tileWidth,
      height: m.gridTileHeight,
      radius: m.tileRadius,
      focused: selected && widget.focused,
      favorite: widget.favorites.contains(entry.id),
      session: entry.id == widget.sessionId,
      originTracker: widget.originTracker,
    );
  }
}

class _VerticalGridClip extends CustomClipper<Rect> {
  const _VerticalGridClip(this.slack);

  /// Room above and below for the lifted tile and its frame; under the gap
  /// between rows, so the next row never shows.
  final double slack;

  // The grid scrolls vertically, so the horizontal slack keeps the focus frame
  // and its glow visible on the edge tiles.
  @override
  Rect getClip(Size size) => Rect.fromLTWH(
    -size.width,
    -slack,
    size.width * 3,
    size.height + 2 * slack,
  );

  @override
  bool shouldReclip(_VerticalGridClip oldClipper) => oldClipper.slack != slack;
}

/// Reports the grid tile under a tap and turns a vertical swipe into ↑/↓.
class _GridTouch extends StatelessWidget {
  const _GridTouch({
    required this.originX,
    required this.originY,
    required this.stepX,
    required this.stepY,
    required this.tileWidth,
    required this.tileHeight,
    required this.columns,
    required this.count,
    required this.child,
  });

  final double originX;
  final double originY;
  final double stepX;
  final double stepY;
  final double tileWidth;
  final double tileHeight;
  final int columns;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null) return child;
    return SwipeToNavigate(
      axis: Axis.vertical,
      step: stepY,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final x = details.localPosition.dx - originX;
          final y = details.localPosition.dy - originY;
          final col = (x / stepX).floor();
          final row = (y / stepY).floor();
          if (col < 0 || col >= columns || row < 0) return;
          if (x - col * stepX > tileWidth || y - row * stepY > tileHeight) {
            return;
          }
          final index = row * columns + col;
          if (index < count) onTouch(TouchItem(TouchArea.tile, index));
        },
        child: child,
      ),
    );
  }
}
