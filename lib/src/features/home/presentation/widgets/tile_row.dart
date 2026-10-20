// Layer 5 — the central tile row (§5.1), the heart of the screen.
//
// Console behaviour: square artwork in a single row anchored on the left. The
// cursor travels freely across the visible tiles; the row only scrolls when
// the selection would leave the screen, and the last visible tile bleeds off
// the right edge. The selected application's name is written in the accent
// colour above its tile, and the focused tile wears the pulsing focus frame.
// The tile itself lives in `catalog_tile.dart`, shared with the folder grid.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/catalog_tile.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class TileRow extends StatefulWidget {
  const TileRow({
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
  State<TileRow> createState() => _TileRowState();
}

class _TileRowState extends State<TileRow> {
  static const _scroll = Duration(milliseconds: 200);

  /// Index of the first fully visible tile; only moves when the selection
  /// would otherwise leave the screen.
  var _first = 0;

  @override
  void didUpdateWidget(covariant TileRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entries, widget.entries)) _first = 0;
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
    final theme = widget.theme;
    final entries = widget.entries;
    if (entries.isEmpty) {
      return Center(
        child: Text(
          widget.strings.text('No apps configured'),
          style: TextStyle(color: theme.muted, fontSize: m.titleFontSize),
        ),
      );
    }

    final step = m.tileSize + m.tileGap;
    final selected = widget.selectedIndex.clamp(0, entries.length - 1);
    _first = _firstVisible(selected, m.visibleTiles);
    final first = _first;
    final from = math.max(0, first - 1);
    final to = math.min(entries.length - 1, first + m.visibleTiles + 1);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final titleWidth = math.min(width - 2 * m.safeInset, m.tileSize * 2.6);
        final titleLeft =
            (m.rowStart +
                    (selected - first) * step +
                    (m.tileSize - titleWidth) / 2)
                .clamp(m.safeInset, width - m.safeInset - titleWidth)
                .toDouble();
        final target = m.rowStart - first * step;

        return ClipRect(
          clipper: const _HorizontalRowClip(),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: target, end: target),
            duration: _scroll,
            curve: Curves.easeOutCubic,
            builder: (context, offset, child) =>
                Transform.translate(offset: Offset(offset, 0), child: child),
            // Prebuilt child: the tiles are not rebuilt on animation ticks.
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = from; i <= to; i++)
                  if (i != selected) _positioned(i, step, selected: false),
                _positioned(selected, step, selected: true),
                Positioned(
                  left: titleLeft - m.rowStart + first * step,
                  top: 0,
                  width: titleWidth,
                  height: m.titleBandHeight,
                  child: AnimatedOpacity(
                    opacity: widget.focused ? 1 : 0,
                    duration: theme.dock.animation,
                    child: SelectedTitle(
                      node: entries[selected],
                      theme: theme,
                      strings: widget.strings,
                      metrics: m,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _positioned(int index, double step, {required bool selected}) {
    final m = widget.metrics;
    final entry = widget.entries[index];
    return Positioned(
      key: ValueKey(entry.id),
      left: index * step,
      top: m.titleBandHeight,
      width: m.tileSize,
      height: m.tileHeight,
      child: FocusFrame(
        active: selected && widget.focused,
        theme: widget.theme,
        unit: m.scale,
        radius: m.tileRadius,
        child: CatalogTile(
          entry: entry,
          width: m.tileSize,
          height: m.tileHeight,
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

class _HorizontalRowClip extends CustomClipper<Rect> {
  const _HorizontalRowClip();

  // Vertical slack keeps the focus frame and its glow visible.
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, -size.height, size.width, size.height * 3);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}
