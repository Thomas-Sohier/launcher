// Layer 5 — responsive metrics (§5.3).
//
// The hard constraint: no structural dimension may depend on a fixed
// resolution. Everything here is derived from ONE scale factor so proportions
// stay identical from a small monitor to a 4K TV, across 16:9 / 16:10 /
// ultrawide. Includes a ~5% TV-overscan safe area.
//
// Design model — a single scale unit
// ----------------------------------
// The UI is authored once for a reference 1080p viewport (see the `_ref*`
// constants). At runtime a single [scale] factor relates the actual viewport
// to that reference (height-driven, since this is a horizontal launcher: tile
// size stays constant across widths and an ultrawide simply shows more tiles).
// EVERY dimension below is `reference × scale`, so nothing can drift out of
// proportion — there are no per-element min/max clamps, only one clamp on the
// scale itself. `settings.uiScale` multiplies the auto scale, giving one knob
// that rescales the whole interface without touching any layout maths.
//
// Note on PPI: Flutter does not expose a monitor's physical size / true DPI on
// Linux, so the auto scale is resolution-derived (which, on a fixed kiosk
// display, is computed once at first layout and never changes afterwards).

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

class ResponsiveMetrics {
  ResponsiveMetrics._({
    required this.screen,
    required this.scale,
    required this.safeInset,
    required this.statusBarHeight,
    required this.dockHeight,
    required this.tileSize,
    required this.tileGap,
    required this.tileRadius,
    required this.dockButtonSize,
    required this.titleFontSize,
    required this.statusFontSize,
    required this.badgeFontSize,
    required this.centerHeight,
    required this.titleStripHeight,
  });

  final Size screen;

  /// The single factor every dimension is derived from. Exposed so widgets can
  /// size incidental chrome (borders, ring widths, badges) off the same unit.
  final double scale;

  /// Uniform safe-area inset applied on all edges (overscan protection).
  final double safeInset;
  final double statusBarHeight;
  final double dockHeight;
  final double centerHeight;

  /// Height reserved *below* the tiles for the selected entry's title, so the
  /// title is never clipped by the scaled tile (kept out of the tile itself).
  final double titleStripHeight;

  /// Side length of a (square by default) tile.
  final double tileSize;
  final double tileGap;
  final double tileRadius;
  final double dockButtonSize;
  final double titleFontSize;
  final double statusFontSize;
  final double badgeFontSize;

  /// How many tiles fit fully across the central band (informational; the row
  /// scrolls, selection stays focal — §5.1).
  int get visibleTiles =>
      math.max(1, ((screen.width - 2 * safeInset) / (tileSize + tileGap)).floor());

  // --- Reference layout, authored for a 1080p viewport (scale == 1.0) -------
  // Overscan at the reference is 0.05 * 1080 = 54 on each edge.
  static const double _refUsableH = 1080 - 2 * 54; // 972
  static const double _refStatusBar = 84;
  static const double _refDock = 150;
  static const double _refTitleStrip = 86;
  // Tiles fill ~72% of the band left between status bar, title strip and dock,
  // leaving headroom for the 1.18× selection scale and the breathing ring.
  static const double _refTileHeight =
      (_refUsableH - _refStatusBar - _refDock - _refTitleStrip) * 0.72; // ~469

  /// Computes metrics for a viewport of [size], honouring the config's overscan
  /// fraction, tile aspect ratio and [uiScale] density multiplier.
  factory ResponsiveMetrics.of(
    Size size, {
    required double overscanFraction,
    required double tileAspectRatio,
    required double cornerRadiusFraction,
    double uiScale = 1.0,
  }) {
    final w = size.width;
    final h = size.height;

    // Safe area: a fraction of the smaller dimension, bounded for sanity.
    final safeInset = (math.min(w, h) * overscanFraction).clamp(8.0, 96.0).toDouble();
    final usableH = h - 2 * safeInset;

    // The one scale factor: height of the usable band vs the reference,
    // multiplied by the user's density knob, clamped to a sane range. The lower
    // bound doubles as the 10-foot legibility floor (§5.3): flooring the scale
    // uniformly keeps every element in proportion, unlike per-element font
    // clamps which would break the homogeneity this model exists to guarantee.
    final autoScale = usableH / _refUsableH;
    final scale = (autoScale * uiScale).clamp(0.5, 3.0).toDouble();

    // Everything below is reference × scale — homogeneous by construction.
    final statusBarHeight = _refStatusBar * scale;
    final dockHeight = _refDock * scale;
    final titleStripHeight = _refTitleStrip * scale;

    // Vertical space actually left for the tile band. With uiScale == 1 this is
    // exactly the reference tile band × scale; with a non-neutral uiScale the
    // tile height is capped so an oversized knob can never overflow the screen.
    final centerHeight =
        math.max(0.0, usableH - statusBarHeight - dockHeight);
    final tileHeight = math.min(
      _refTileHeight * scale,
      math.max(0.0, centerHeight - titleStripHeight) * 0.98,
    );
    final tileWidth = tileHeight * tileAspectRatio;

    // Wide enough that a selected tile (scaled 1.18× + breathing ring) never
    // touches its neighbours.
    final tileGap = tileWidth * 0.20;
    final tileRadius = tileWidth * cornerRadiusFraction;
    final dockButtonSize = dockHeight * 0.52;

    // Typography, all off the same scale.
    final titleFontSize = titleStripHeight * 0.44;
    final statusFontSize = statusBarHeight * 0.34;
    final badgeFontSize = tileHeight * 0.085;

    return ResponsiveMetrics._(
      screen: size,
      scale: scale,
      safeInset: safeInset,
      statusBarHeight: statusBarHeight,
      dockHeight: dockHeight,
      centerHeight: centerHeight,
      titleStripHeight: titleStripHeight,
      tileSize: tileWidth, // width of a tile
      tileGap: tileGap,
      tileRadius: tileRadius,
      dockButtonSize: dockButtonSize,
      titleFontSize: titleFontSize,
      statusFontSize: statusFontSize,
      badgeFontSize: badgeFontSize,
    );
  }
}
