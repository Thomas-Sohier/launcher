// Layer 5 — the central tile row (§5.1), the heart of the screen.
//
// Switch behaviour: selection stays at a fixed focal position; the row slides
// so the selected card is centred. Cards are landscape; the app name (and an
// optional subtitle) live *inside* the card over a bottom scrim. Neighbours
// recede in scale + opacity so exactly one card ever reads as selected. The
// focused card wears a thin white ring + subtle glow. Missing art → a coloured
// placeholder with the app's initial.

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

  // Graduated sizing by distance from the selection (Selected > Adjacent >
  // Peripheral). The focal card is the reference size; neighbours recede in
  // both scale and opacity so exactly one card ever reads as selected.
  static const double _selectedScale = 1.0;
  static const double _adjacentScale = 0.9;
  static const double _peripheralScale = 0.82;
  static const double _adjacentOpacity = 0.88;
  static const double _peripheralOpacity = 0.55;

  static double _scaleForDistance(int d) => d == 0
      ? _selectedScale
      : d == 1
          ? _adjacentScale
          : _peripheralScale;

  static double _opacityForDistance(int d) => d == 0
      ? 1.0
      : d == 1
          ? _adjacentOpacity
          : _peripheralOpacity;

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

    return LayoutBuilder(
      builder: (context, outer) {
        final rowHeight = outer.maxHeight;
        final centre = outer.maxWidth / 2;
        final targetOffset = centre - (sel * step + m.tileSize / 2);
        final top = (rowHeight - m.tileHeight) / 2;

        // Clip only horizontally (cards sliding off the sides) so the selected
        // card's ring/glow is never cut top or bottom.
        return ClipRect(
          clipper: _HorizontalRowClip(),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: targetOffset, end: targetOffset),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, offset, _) {
              Widget tileAt(int i) {
                final d = (i - sel).abs();
                return Positioned(
                  left: offset + i * step,
                  top: top,
                  child: _Tile(
                    entry: entries[i],
                    width: m.tileSize,
                    height: m.tileHeight,
                    radius: m.tileRadius,
                    theme: theme,
                    selected: i == sel,
                    focused: focused,
                    scale: _scaleForDistance(d),
                    opacity: _opacityForDistance(d),
                    titleFontSize: m.titleFontSize,
                    subtitleFontSize: m.subtitleFontSize,
                    badgeFontSize: m.badgeFontSize,
                    assetsRoot: assetsRoot,
                  ),
                );
              }

              // Paint from the farthest card inward, selected last, so nearer
              // cards overlap farther ones and the selected card's ring is
              // never covered by a neighbour.
              final order = [
                for (var i = 0; i < entries.length; i++)
                  if (i != sel) i
              ]..sort((a, b) => (b - sel).abs().compareTo((a - sel).abs()));
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final i in order) tileAt(i),
                  tileAt(sel),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.entry,
    required this.width,
    required this.height,
    required this.radius,
    required this.theme,
    required this.selected,
    required this.focused,
    required this.scale,
    required this.opacity,
    required this.titleFontSize,
    required this.subtitleFontSize,
    required this.badgeFontSize,
    required this.assetsRoot,
  });

  final MenuEntry entry;
  final double width;
  final double height;
  final double radius;
  final LauncherTheme theme;
  final bool selected;
  final bool focused;
  final double scale;
  final double opacity;
  final double titleFontSize;
  final double subtitleFontSize;
  final double badgeFontSize;
  final String assetsRoot;

  static const Duration _anim = Duration(milliseconds: 240);
  static const Curve _curve = Curves.easeOutCubic;

  @override
  Widget build(BuildContext context) {
    final highlight = selected && focused;
    final art = _art();

    // White focus ring: a thin (2–3 px) outline just outside the card, radius
    // slightly larger than the card's, drawn via negative insets so it is never
    // clipped and does not shift the layout. Sized off the shorter edge.
    final gap = height * 0.03;
    final ringWidth = (height * 0.011).clamp(2.0, 3.0).toDouble();

    return AnimatedScale(
      scale: scale,
      duration: _anim,
      curve: _curve,
      child: AnimatedOpacity(
        opacity: opacity,
        duration: _anim,
        curve: _curve,
        child: SizedBox(
          width: width,
          height: height,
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
                      // Very subtle glow so focus stays visible on a
                      // low-contrast TV without reading as a neon effect.
                      boxShadow: [
                        BoxShadow(
                          color: Colors.white.withValues(alpha: 0.16),
                          blurRadius: height * 0.06,
                          spreadRadius: height * 0.004,
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: theme.tilePlaceholder,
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
                      _labelOverlay(),
                      if (entry.badge != null)
                        Positioned(
                          top: height * 0.06,
                          right: height * 0.06,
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
      ),
    );
  }

  /// Bottom scrim + app name (and optional subtitle), rendered by the UI so the
  /// typography is consistent across every card.
  Widget _labelOverlay() {
    final subtitle = entry.subtitle;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(
          height * 0.08,
          height * 0.22,
          height * 0.08,
          height * 0.07,
        ),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0xB3000000)],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              entry.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: titleFontSize,
                fontWeight: FontWeight.w700,
                height: 1.05,
              ),
            ),
            if (subtitle != null && subtitle.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: height * 0.02),
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: subtitleFontSize,
                    fontWeight: FontWeight.w500,
                    height: 1.1,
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
    // Deterministic colour from the title so placeholders stay stable, with the
    // app's initial as a stand-in logo (the name is drawn by the overlay).
    final hash = entry.title.codeUnits.fold<int>(0, (a, c) => a + c);
    final hue = (hash * 37) % 360;
    final color = HSVColor.fromAHSV(1, hue.toDouble(), 0.35, 0.28).toColor();
    final initial =
        entry.title.isEmpty ? '?' : entry.title.characters.first.toUpperCase();
    return Container(
      color: color,
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.95),
          fontSize: height * 0.42,
          fontWeight: FontWeight.w800,
          height: 1.0,
        ),
      ),
    );
  }
}

/// Small pill that badges a card (e.g. "PC", "GBA"). Sizes off the central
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
/// untouched — used so the selected card's ring/glow (which extends a few
/// pixels above/below the card) is not cut off.
class _HorizontalRowClip extends CustomClipper<Rect> {
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, -size.height, size.width, size.height * 3);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}
