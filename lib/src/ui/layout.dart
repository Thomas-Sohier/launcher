// --- Riverpod Integration ---------------------------------------------------

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

/// Tient la résolution actuelle du viewport (mise à jour par le root widget).
final screenSizeProvider = StateProvider<Size>((ref) => const Size(1920, 1080));

/// Provider principal : ne se recalcule QUE si la résolution change
/// ou si l'utilisateur touche au slider/knob `uiScale` dans les réglages.
final responsiveMetricsProvider = Provider<ResponsiveMetrics>((ref) {
  final size = ref.watch(screenSizeProvider);
  final uiScale = ref.watch(settingsProvider.select((s) => s.uiScale));

  return ResponsiveMetrics.of(
    size,
    uiScale: uiScale,
  );
});

// --- Domain Model -----------------------------------------------------------

@immutable
class ResponsiveMetrics {
  // Constantes de design console (§5.3)
  static const double _defaultOverscan = 0.05; // 5% de safe area TV (54px en 1080p)
  static const double _defaultTileAspectRatio = 16 / 10; // Format carte paysage
  static const double _defaultCornerRadius = 0.08; // Arrondi Switch style

  const ResponsiveMetrics._({
    required this.screen,
    required this.scale,
    required this.safeInset,
    required this.statusBarHeight,
    required this.dockHeight,
    required this.tileSize,
    required this.tileHeight,
    required this.tileGap,
    required this.tileRadius,
    required this.dockButtonSize,
    required this.titleFontSize,
    required this.subtitleFontSize,
    required this.statusFontSize,
    required this.badgeFontSize,
    required this.centerHeight,
    required this.indicatorHeight,
  });

  final Size screen;
  final double scale;
  final double safeInset;
  final double statusBarHeight;
  final double dockHeight;
  final double centerHeight;
  final double indicatorHeight;
  final double tileSize;
  final double tileHeight;
  final double tileGap;
  final double tileRadius;
  final double dockButtonSize;
  final double titleFontSize;
  final double subtitleFontSize;
  final double statusFontSize;
  final double badgeFontSize;

  int get visibleTiles => math.max(1, ((screen.width - 2 * safeInset) / (tileSize + tileGap)).floor());

  // --- Constantes de référence 1080p -----------------------------------------
  static const double _refUsableH = 1080 - 2 * 54; // 972
  static const double _refStatusBar = 84;
  static const double _refDock = 150;
  static const double _refIndicator = 44;
  static const double _tileWidthFraction = 0.27;
  static const double _tileBandFill = 0.90;

  /// Calcule les métriques. Les fractions géométriques ont maintenant des
  /// valeurs par défaut conformes au design guide console.
  factory ResponsiveMetrics.of(
    Size size, {
    double overscanFraction = _defaultOverscan,
    double tileAspectRatio = _defaultTileAspectRatio,
    double cornerRadiusFraction = _defaultCornerRadius,
    double uiScale = 1.0,
  }) {
    final w = size.width;
    final h = size.height;

    final safeInset = (math.min(w, h) * overscanFraction).clamp(8.0, 96.0).toDouble();
    final usableH = h - 2 * safeInset;

    final autoScale = usableH / _refUsableH;
    final scale = (autoScale * uiScale).clamp(0.5, 3.0).toDouble();

    final statusBarHeight = _refStatusBar * scale;
    final dockHeight = _refDock * scale;
    final indicatorHeight = _refIndicator * scale;
    final centerHeight = math.max(0.0, usableH - statusBarHeight - dockHeight);

    final tileBand = math.max(0.0, centerHeight - indicatorHeight);
    final maxTileHeight = tileBand * _tileBandFill;
    var tileWidth = w * _tileWidthFraction;
    var tileHeight = tileWidth / tileAspectRatio;
    if (tileHeight > maxTileHeight) {
      tileHeight = maxTileHeight;
      tileWidth = tileHeight * tileAspectRatio;
    }

    final tileGap = tileWidth * 0.06;
    final tileRadius = tileHeight * cornerRadiusFraction;
    final dockButtonSize = dockHeight * 0.52;

    final titleFontSize = tileHeight * 0.12;
    final subtitleFontSize = tileHeight * 0.072;
    final statusFontSize = statusBarHeight * 0.34;
    final badgeFontSize = tileHeight * 0.075;

    return ResponsiveMetrics._(
      screen: size,
      scale: scale,
      safeInset: safeInset,
      statusBarHeight: statusBarHeight,
      dockHeight: dockHeight,
      centerHeight: centerHeight,
      indicatorHeight: indicatorHeight,
      tileSize: tileWidth,
      tileHeight: tileHeight,
      tileGap: tileGap,
      tileRadius: tileRadius,
      dockButtonSize: dockButtonSize,
      titleFontSize: titleFontSize,
      subtitleFontSize: subtitleFontSize,
      statusFontSize: statusFontSize,
      badgeFontSize: badgeFontSize,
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
          tileHeight == other.tileHeight;

  @override
  int get hashCode => Object.hash(
        screen,
        scale,
        safeInset,
        dockHeight,
        dockButtonSize,
        tileSize,
        tileHeight,
      );
}
