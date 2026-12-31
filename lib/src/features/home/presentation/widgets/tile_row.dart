// Layer 5 — the central tile row (§5.1), the heart of the screen.
//
// Artwork in a single row anchored on the left margin, a whole number of tiles
// between the margins. The cursor travels freely across the visible tiles; the
// row only scrolls when the selection would leave them. The selected
// application's name is written above the row, and the focused tile rises and
// wears the focus frame.
// The tile itself lives in `catalog_tile.dart`, shared with the folder grid.

import 'dart:math' as math;

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/features/home/application/launch_origin_tracker.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_cache.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_title_band.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';

class TileRow extends StatefulWidget {
  const TileRow({
    super.key,
    required this.entries,
    required this.selectedIndex,
    required this.metrics,
    required this.focused,
    this.favorites = const {},
    this.sessionId,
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

  /// Time played with the selected application (`42 h`).
  final String? played;
  final GameMetadata? metadata;
  final LaunchOriginTracker? originTracker;

  @override
  State<TileRow> createState() => _TileRowState();
}

class _TileRowState extends State<TileRow> {
  final _tiles = TileCache();

  /// Index of the first fully visible tile; only moves when the selection
  /// would otherwise leave the screen.
  var _first = 0;

  @override
  void didUpdateWidget(covariant TileRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entries, widget.entries)) {
      _first = 0;
      _tiles.clear();
    }
  }

  int _firstVisible(int selected, int visible) {
    var first = _first;
    if (selected < first) first = selected;
    if (selected > first + visible - 1) first = selected - visible + 1;
    return first.clamp(0, math.max(0, widget.entries.length - visible));
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;
    final entries = widget.entries;
    if (entries.isEmpty) return const NoAppsMessage();

    final step = m.tileSize + m.tileGap;
    final selected = widget.selectedIndex.clamp(0, entries.length - 1);
    _first = _firstVisible(selected, m.visibleTiles);
    final first = _first;
    final lastVisible = math.min(
      entries.length - 1,
      first + m.visibleTiles - 1,
    );
    final from = math.max(0, first - 1);
    final to = math.min(entries.length - 1, first + m.visibleTiles + 1);

    final originX = m.rowStart;
    final target = originX - first * step;

    final row = TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: target, end: target),
      duration: context.motion.medium,
      curve: context.motion.standard,
      builder: (context, offset, _) {
        final scrolling = (offset - target).abs() > 0.5;
        final start = scrolling ? from : first;
        final end = scrolling ? to : lastVisible;
        return ClipRect(
          // Off-screen neighbours are only mounted during a horizontal scroll
          // and clipped at the row margin so they never peek in; at rest, the
          // clip is lifted so the first/last tile's drop shadow is never
          // hard-cut against the background.
          clipBehavior: scrolling ? Clip.hardEdge : Clip.none,
          clipper: _HorizontalRowClip(m.rowStart - m.tileGap),
          child: Transform.translate(
            offset: Offset(offset, 0),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = start; i <= end; i++)
                  if (i != selected) _positioned(i, step, selected: false),
                _positioned(selected, step, selected: true),
              ],
            ),
          ),
        );
      },
    );
    // Touch: the tiles move under a transform and leave the stack's
    // bounds, so the row finds the tile under the finger itself. A swipe
    // walks the row one tile per tile width.
    return SwipeToNavigate(
      axis: Axis.horizontal,
      step: step,
      child: _TileTapRegion(
        originX: target,
        top: m.titleBandHeight,
        step: step,
        tileWidth: m.tileSize,
        tileHeight: m.tileHeight,
        count: entries.length,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            row,
            // Outside the scroll transform: the title stays aligned with
            // the visible row edges.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: TileTitleBand(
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
            ),
          ],
        ),
      ),
    );
  }

  Widget _positioned(int index, double step, {required bool selected}) {
    final m = widget.metrics;
    final entry = widget.entries[index];
    return _tiles.positioned(
      entry: entry,
      left: index * step,
      top: m.titleBandHeight,
      width: m.tileSize,
      height: m.tileHeight,
      radius: m.tileRadius,
      focused: selected && widget.focused,
      favorite: widget.favorites.contains(entry.id),
      session: entry.id == widget.sessionId,
      originTracker: widget.originTracker,
    );
  }
}

/// Reports the tile under a tap: tile `i` spans `originX + i * step` over
/// [tileWidth], below [top].
class _TileTapRegion extends StatelessWidget {
  const _TileTapRegion({
    required this.originX,
    required this.top,
    required this.step,
    required this.tileWidth,
    required this.tileHeight,
    required this.count,
    required this.child,
  });

  final double originX;
  final double top;
  final double step;
  final double tileWidth;
  final double tileHeight;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        final local = details.localPosition;
        if (local.dy < top || local.dy > top + tileHeight) return;
        final x = local.dx - originX;
        final index = (x / step).floor();
        if (index < 0 || index >= count || x - index * step > tileWidth) {
          return;
        }
        onTouch(TouchItem(TouchArea.tile, index));
      },
      child: child,
    );
  }
}

class _HorizontalRowClip extends CustomClipper<Rect> {
  const _HorizontalRowClip(this.inset);

  /// Cut from both sides of the screen.
  final double inset;

  // Vertical slack keeps the focus frame and its glow visible.
  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(inset, -size.height, size.width - inset, size.height * 2);

  @override
  bool shouldReclip(_HorizontalRowClip oldClipper) => inset != oldClipper.inset;
}
