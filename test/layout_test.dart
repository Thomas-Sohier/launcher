import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';

ResponsiveMetrics metricsFor(double w, double h) => ResponsiveMetrics.of(
      Size(w, h),
      overscanFraction: 0.05,
      tileAspectRatio: 1.0,
      cornerRadiusFraction: 0.14,
    );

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

    test('layout regions sum within the usable height', () {
      final m = metricsFor(1920, 1080);
      final usable = 1080 - 2 * m.safeInset;
      expect(m.statusBarHeight + m.dockHeight + m.centerHeight,
          closeTo(usable, 0.001));
    });

    test('ultrawide fits more tiles than a narrow 16:9', () {
      final wide = metricsFor(3440, 1440);
      final normal = metricsFor(1920, 1080);
      expect(wide.visibleTiles, greaterThanOrEqualTo(normal.visibleTiles));
    });

    test('typography respects the 10-foot legibility floor', () {
      final m = metricsFor(800, 480);
      expect(m.titleFontSize, greaterThanOrEqualTo(16));
      expect(m.statusFontSize, greaterThanOrEqualTo(14));
    });
  });
}
