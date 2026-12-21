import 'dart:ui';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

ResponsiveMetrics metricsFor(double w, double h) => ResponsiveMetrics.of(
  Size(w, h),
  overscanFraction: 0.05,
  tileAspectRatio: 1.0,
  cornerRadiusFraction: 0.14,
);

LauncherStyle styleFor(ResponsiveMetrics m) =>
    LauncherTheme(accent: const Color(0xFF00E5FF)).at(m.scale);

void main() {
  group('ResponsiveMetrics', () {
    test('no dimension is a hard-coded pixel constant across resolutions', () {
      final small = metricsFor(1280, 720);
      final tv4k = metricsFor(3840, 2160);
      // Tiles scale with the viewport, not fixed.
      expect(tv4k.tileSize, greaterThan(small.tileSize));
      expect(tv4k.statusBarHeight, greaterThan(small.statusBarHeight));
    });

    test('safe-area inset is clamped to sane bounds', () {
      final tiny = metricsFor(640, 360);
      final huge = metricsFor(7680, 4320);
      expect(tiny.safeInset, greaterThanOrEqualTo(8));
      expect(huge.safeInset, lessThanOrEqualTo(96));
    });

    test('layout regions fill the screen below the top safe area', () {
      final m = metricsFor(1920, 1080);
      // The footer reaches the bottom edge, like the console HOME menu.
      final usable = 1080 - m.safeInset;
      expect(
        m.statusBarHeight + m.centerHeight + m.dockHeight + m.footerHeight,
        closeTo(usable, 0.001),
      );
      expect(
        m.titleBandHeight + m.tileHeight,
        lessThanOrEqualTo(m.centerHeight),
      );
    });

    test('the interface size scales everything and keeps the row off the '
        'dock', () {
      for (final size in const [Size(1280, 720), Size(1920, 1080)]) {
        final normal = ResponsiveMetrics.of(size);
        for (final uiScale in const [.75, 1.0, 1.25, 1.5]) {
          final m = ResponsiveMetrics.of(size, uiScale: uiScale);
          expect(m.scale, closeTo(normal.scale * uiScale, 1e-9));
          expect(styleFor(m).home.statusSize, greaterThanOrEqualTo(16));
          // Room for the focus frame between the row and the dock.
          expect(
            m.titleBandHeight + m.tileHeight + 20 * m.scale,
            lessThanOrEqualTo(m.centerHeight),
            reason: '$size at $uiScale',
          );
        }
      }
    });

    test('square tiles leave the next one bleeding off a 16:9 screen', () {
      final m = metricsFor(1920, 1080);
      expect(m.tileSize, m.tileHeight);
      // Five between the margins (the first flush with the bars), a sixth cut.
      expect(m.rowStart, m.safeInset);
      expect(m.visibleTiles, 5);
      final sixth = m.rowStart + 5 * (m.tileSize + m.tileGap);
      expect(sixth, lessThan(1920));
      expect(sixth + m.tileSize, greaterThan(1920));
    });

    test('ultrawide fits more tiles than a narrow 16:9', () {
      final wide = metricsFor(3440, 1440);
      final normal = metricsFor(1920, 1080);
      expect(wide.visibleTiles, greaterThanOrEqualTo(normal.visibleTiles));
    });

    test('typography respects the 10-foot legibility floor', () {
      final m = metricsFor(800, 480);
      final home = styleFor(m).home;
      expect(home.titleSize, greaterThanOrEqualTo(16));
      expect(home.statusSize, greaterThanOrEqualTo(14));
    });
  });
}
