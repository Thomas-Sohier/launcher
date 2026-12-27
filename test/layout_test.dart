import 'dart:ui';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';

ResponsiveMetrics metricsFor(double w, double h) =>
    ResponsiveMetrics.of(Size(w, h), cornerRadiusFraction: 0.14);

LauncherStyle styleFor(ResponsiveMetrics m) =>
    LauncherTheme(accent: const Color(0xFF38BDF8)).at(m.scale);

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

    test('the bars and the stage fill the screen', () {
      final m = metricsFor(1920, 1080);
      expect(
        m.statusBarHeight + m.centerHeight + m.footerHeight,
        closeTo(1080, 0.001),
      );
      expect(
        m.titleBandHeight + m.tileHeight + m.dockTopGap + m.dockHeight,
        lessThanOrEqualTo(m.centerHeight),
      );
    });

    test('the mock-up dimensions at 1280x720, and the same proportions on the '
        'other screens', () {
      for (final size in const [
        Size(1280, 720),
        Size(1920, 1080),
        Size(1280, 800),
        Size(2560, 1600),
      ]) {
        final m = ResponsiveMetrics.of(size);
        final px = size.width / 1280;
        void at(double actual, double expected) =>
            expect(actual, closeTo(expected * px, 1e-6), reason: '$size');
        at(m.statusBarHeight, 56);
        at(m.footerHeight, 40);
        at(m.avatarSize, 36);
        at(m.safeInset, 28);
        at(m.rowStart, 32);
        at(m.dockButtonSize, 44);
        at(m.tileSize, 292);
        at(m.tileHeight, 292);
        at(m.tileGap, 16);
        at(m.tileRadius, 12);
      }
    });

    test('the interface size scales everything and keeps room around the '
        'stage', () {
      for (final size in const [Size(1280, 720), Size(1920, 1080)]) {
        final normal = ResponsiveMetrics.of(size);
        for (final uiScale in const [.75, 1.0, 1.25, 1.5]) {
          final m = ResponsiveMetrics.of(size, uiScale: uiScale);
          expect(m.scale, closeTo(normal.scale * uiScale, 1e-9));
          // The name of the focused dock button hangs under it.
          expect(
            m.titleBandHeight +
                m.tileHeight +
                m.dockTopGap +
                m.dockHeight +
                56 * m.scale,
            lessThanOrEqualTo(m.centerHeight),
            reason: '$size at $uiScale',
          );
        }
      }
    });

    test('grid_columns tiles, from 3 to 5, fill the row from margin to '
        'margin', () {
      for (final (columns, shown) in [(3, 3), (4, 4), (5, 5), (8, 5)]) {
        final m = ResponsiveMetrics.of(
          const Size(1920, 1080),
          gridColumns: columns,
        );
        expect(m.rowColumns, shown);
        expect(m.visibleTiles, shown);
        expect(
          shown * m.tileSize + (shown - 1) * m.tileGap,
          closeTo(1920 - 2 * m.rowStart, 1e-6),
        );
      }
    });

    test('ultrawide fits more tiles than a narrow 16:9', () {
      final wide = metricsFor(3440, 1440);
      final normal = metricsFor(1920, 1080);
      expect(wide.visibleTiles, greaterThan(normal.visibleTiles));
      // Still from margin to margin.
      expect(
        wide.rowColumns * wide.tileSize + (wide.rowColumns - 1) * wide.tileGap,
        closeTo(3440 - 2 * wide.rowStart, 1e-6),
      );
    });

    test('typography keeps a legibility floor under the mock-up size', () {
      final m = metricsFor(800, 480);
      final home = styleFor(m).home;
      expect(home.titleSize, greaterThanOrEqualTo(16));
      expect(home.statusSize, greaterThanOrEqualTo(10));
    });
  });
}
