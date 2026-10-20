// Layer 5 — the open-folder grid (§5.1).
//
// Entering a folder switches the home tiles from the console row to a grid of
// smaller tiles: two rows give a group its own shape, anchored left like the
// row so the two views line up. The selected title stays in the band above,
// centred on the selected column, and the grid scrolls by whole rows when the
// selection leaves the two visible ones.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/catalog_tile.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class TileGrid extends StatefulWidget {
  const TileGrid({
    super.key,
    required this.entries,
    required this.selectedIndex,
    required this.metrics,
    required this.theme,
    required this.focused,
    required this.assetsRoot,
    required this.strings,
    this.favorites = const {},
    this.sessionId,
  });

  final List<CatalogNode> entries;
  final int selectedIndex;
  final ResponsiveMetrics metrics;
  final LauncherTheme theme;
  final bool focused;
  final String assetsRoot;
  final AppStrings strings;

  /// Ids pinned into the favourites row: those tiles wear a star.
  final Set<String> favorites;

  /// Id of the session kept at the launcher: its tile wears the indicator.
  final String? sessionId;

  @override
  State<TileGrid> createState() => _TileGridState();
}

class _TileGridState extends State<TileGrid> {
  static const _scroll = Duration(milliseconds: 200);

  /// First visible row; only moves when the selection would leave the screen.
  var _firstRow = 0;

  @override
  void didUpdateWidget(covariant TileGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entries, widget.entries)) _firstRow = 0;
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
    final theme = widget.theme;
    final strings = widget.strings;
    final entries = widget.entries;
    if (entries.isEmpty) {
      return Center(
        child: Text(
          strings.text('No apps configured'),
          style: TextStyle(color: theme.muted, fontSize: m.titleFontSize),
        ),
      );
    }

    final columns = m.gridColumns;
    final rowCount = (entries.length + columns - 1) ~/ columns;
    final visibleRows = math.min(ResponsiveMetrics.gridRows, rowCount);
    final selected = widget.selectedIndex.clamp(0, entries.length - 1);
    _firstRow = _firstVisibleRow(selected ~/ columns, rowCount, visibleRows);

    final stepX = m.gridTileSize + m.gridGap;
    final stepY = m.gridTileHeight + m.gridGap;
    final column = selected % columns;
    final titleWidth = math.min(
      m.screen.width - 2 * m.safeInset,
      m.gridTileSize * 2.6,
    );
    final titleLeft =
        (m.rowStart + column * stepX + (m.gridTileSize - titleWidth) / 2)
            .clamp(m.safeInset, m.screen.width - m.safeInset - titleWidth)
            .toDouble();
    // Rows are laid out from a small inset so the focus frame of the first and
    // last visible rows is not sliced by the scrolling viewport.
    final top = m.gridRowInset - _firstRow * stepY;
    final lastRow = math.min(rowCount - 1, _firstRow + visibleRows);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: m.titleBandHeight,
          child: Stack(
            children: [
              Positioned(
                left: titleLeft,
                top: 0,
                width: titleWidth,
                height: m.titleBandHeight,
                child: AnimatedOpacity(
                  opacity: widget.focused ? 1 : 0,
                  duration: theme.dock.animation,
                  child: SelectedTitle(
                    node: entries[selected],
                    theme: theme,
                    strings: strings,
                    metrics: m,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ClipRect(
            clipper: const _VerticalGridClip(),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: top, end: top),
              duration: _scroll,
              curve: Curves.easeOutCubic,
              builder: (context, offset, child) =>
                  Transform.translate(offset: Offset(0, offset), child: child),
              // Prebuilt child: the tiles are not rebuilt on animation ticks.
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var row = _firstRow; row <= lastRow; row++)
                    for (var col = 0; col < columns; col++)
                      if (row * columns + col < entries.length)
                        _positioned(
                          row * columns + col,
                          column: col,
                          row: row,
                          stepX: stepX,
                          stepY: stepY,
                          selected: row * columns + col == selected,
                        ),
                ],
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
    required bool selected,
  }) {
    final m = widget.metrics;
    final entry = widget.entries[index];
    return Positioned(
      key: ValueKey(entry.id),
      left: m.rowStart + column * stepX,
      top: row * stepY,
      width: m.gridTileSize,
      height: m.gridTileHeight,
      child: FocusFrame(
        active: selected && widget.focused,
        theme: widget.theme,
        unit: m.scale,
        radius: m.tileRadius,
        child: CatalogTile(
          entry: entry,
          width: m.gridTileSize,
          height: m.gridTileHeight,
          radius: m.tileRadius,
          theme: widget.theme,
          badgeFontSize: m.badgeFontSize,
          assetsRoot: widget.assetsRoot,
          favorite: widget.favorites.contains(entry.id),
          strings: widget.strings,
          session: entry.id == widget.sessionId,
        ),
      ),
    );
  }
}

class _VerticalGridClip extends CustomClipper<Rect> {
  const _VerticalGridClip();

  // The grid scrolls vertically, so the horizontal slack keeps the focus frame
  // and its glow visible on the edge tiles.
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(-size.width, 0, size.width * 3, size.height);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}
