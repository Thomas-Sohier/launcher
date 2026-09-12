// Layer 5 — the central tile row (§5.1), the heart of the screen.
//
// Switch behaviour: selection stays at a fixed focal position; the row slides
// so the selected tile is centred. The selected tile is scaled up and clearly
// focused; its title sits in a dedicated strip *below* the tiles (kept out of
// the scaled tile so it is never clipped). Missing art → coloured placeholder.

import 'dart:io';

import 'package:flutter/material.dart';

import '../config/config_model.dart';
import 'layout.dart';
import 'theme.dart';

class TileRow extends StatelessWidget {
  const TileRow({
    super.key,
    required this.entries,
    required this.selectedIndex,
    required this.metrics,
    required this.theme,
    required this.focused,
    required this.assetsRoot,
  });

  final List<MenuEntry> entries;
  final int selectedIndex;
  final ResponsiveMetrics metrics;
  final LauncherTheme theme;

  /// Whether the tile row (vs the dock) currently holds focus.
  final bool focused;

  /// Base directory that relative icon paths resolve against.
  final String assetsRoot;

  static const double _selectedScale = 1.18;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    if (entries.isEmpty) {
      return SizedBox(
        height: m.centerHeight,
        child: Center(
          child: Text('No apps configured',
              style: TextStyle(color: theme.muted, fontSize: m.titleFontSize)),
        ),
      );
    }

    final step = m.tileSize + m.tileGap;
    final sel = selectedIndex.clamp(0, entries.length - 1);

    // Adapt to the height actually granted by the parent (which may be a little
    // less than centerHeight once the section label is accounted for), so the
    // fixed title strip + tile band never overflow.
    return LayoutBuilder(
      builder: (context, outer) {
        final totalHeight = outer.maxHeight;
        final titleStrip =
            m.titleStripHeight.clamp(0.0, totalHeight * 0.25).toDouble();
        final rowHeight = totalHeight - titleStrip;
        return Column(
          children: [
            SizedBox(
              height: rowHeight,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final centre = constraints.maxWidth / 2;
                  final targetOffset = centre - (sel * step + m.tileSize / 2);
                  final top = (rowHeight - m.tileSize) / 2;
                  // Clip only horizontally (tiles sliding off the sides) so the
                  // selected tile's breathing ring is never cut top/bottom.
                  return ClipRect(
                  clipper: _HorizontalRowClip(),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: targetOffset, end: targetOffset),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    builder: (context, offset, _) {
                      Widget tileAt(int i) => Positioned(
                            left: offset + i * step,
                            top: top,
                            child: _Tile(
                              entry: entries[i],
                              size: m.tileSize,
                              radius: m.tileRadius,
                              theme: theme,
                              selected: i == sel,
                              focused: focused,
                              scale: i == sel ? _selectedScale : 1.0,
                              badgeFontSize: m.badgeFontSize,
                              assetsRoot: assetsRoot,
                            ),
                          );
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // Draw every non-selected tile first, then the
                          // selected one on top so its breathing ring is never
                          // covered by a neighbour.
                          for (var i = 0; i < entries.length; i++)
                            if (i != sel) tileAt(i),
                          tileAt(sel),
                        ],
                      );
                    },
                  ),
                );
              },
            ),
          ),
          SizedBox(
            height: titleStrip,
            child: Center(
              child: Text(
                entries[sel].title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.onSurface,
                  fontSize: m.titleFontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          ],
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.entry,
    required this.size,
    required this.radius,
    required this.theme,
    required this.selected,
    required this.focused,
    required this.scale,
    required this.badgeFontSize,
    required this.assetsRoot,
  });

  final MenuEntry entry;
  final double size;
  final double radius;
  final LauncherTheme theme;
  final bool selected;
  final bool focused;
  final double scale;
  final double badgeFontSize;
  final String assetsRoot;

  @override
  Widget build(BuildContext context) {
    final highlight = selected && focused;
    final art = _art();

    // Breathing white ring: a gap between the tile and an outer white outline,
    // drawn *outside* the tile via negative insets so it never gets clipped and
    // does not shift the layout (the SizedBox stays `size`).
    final gap = size * 0.05;
    final ringWidth = (size * 0.018).clamp(2.0, 5.0).toDouble();

    return AnimatedScale(
      scale: scale,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (highlight)
              Positioned(
                left: -gap,
                top: -gap,
                right: -gap,
                bottom: -gap,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius + gap),
                    border: Border.all(
                      color: theme.selectionRing,
                      width: ringWidth,
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: highlight
                      ? Color.lerp(theme.tilePlaceholder, Colors.white, 0.05)
                      : theme.tilePlaceholder,
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                    width: 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (art != null)
                      Image.file(art,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _placeholder())
                    else
                      _placeholder(),
                    if (entry.badge != null)
                      Positioned(
                        top: size * 0.05,
                        right: size * 0.05,
                        child: _Badge(
                          text: entry.badge!,
                          theme: theme,
                          fontSize: badgeFontSize,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  File? _art() {
    final icon = entry.icon;
    if (icon == null || icon.isEmpty) return null;
    final path = icon.startsWith('/') ? icon : '$assetsRoot/$icon';
    final f = File(path);
    return f.existsSync() ? f : null;
  }

  Widget _placeholder() {
    // Deterministic colour from the title so placeholders stay stable.
    final hash = entry.title.codeUnits.fold<int>(0, (a, c) => a + c);
    final hue = (hash * 37) % 360;
    final color = HSVColor.fromAHSV(1, hue.toDouble(), 0.35, 0.28).toColor();
    return Container(
      color: color,
      alignment: Alignment.center,
      padding: EdgeInsets.all(size * 0.08),
      child: Text(
        entry.title,
        textAlign: TextAlign.center,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.9),
          fontSize: size * 0.11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Small pill that badges a tile (e.g. "PC", "GBA"). Sizes off the central
/// scale unit ([fontSize] comes from `metrics.badgeFontSize`) and echoes the
/// dock buttons' visual language — a rounded, bordered chip — while keeping a
/// dark scrim so it stays legible over bright cover art.
class _Badge extends StatelessWidget {
  const _Badge({
    required this.text,
    required this.theme,
    required this.fontSize,
  });
  final String text;
  final LauncherTheme theme;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final borderWidth = (fontSize * 0.09).clamp(1.0, 3.0).toDouble();
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: fontSize * 0.6,
        vertical: fontSize * 0.28,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: theme.accent.withValues(alpha: 0.55),
          width: borderWidth,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: theme.accent,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          letterSpacing: fontSize * 0.02,
          height: 1.0,
        ),
      ),
    );
  }
}

/// Clips a widget on the horizontal axis only, leaving vertical overflow
/// untouched — used so the selected tile's breathing ring (which extends a few
/// pixels above/below the tile band) is not cut off.
class _HorizontalRowClip extends CustomClipper<Rect> {
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, -size.height, size.width, size.height * 3);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}
