import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_title_band.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

CatalogApplicationAdapter _app(String id, String title) =>
    CatalogApplicationAdapter(
      namespace: 'test',
      sourceId: id,
      title: title,
      launchSpec: ApplicationLaunchSpec(executable: id),
    );

void main() {
  for (final screen in const [Size(1280, 720), Size(1920, 1080)]) {
    group('TileTitleBand ${screen.width.toInt()}', () {
      final metrics = ResponsiveMetrics.of(screen);

      Future<Rect> titleRect(
        WidgetTester tester,
        List<CatalogNode> entries,
        int selected,
      ) async {
        tester.view.physicalSize = screen;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LauncherScope(
                theme: LauncherTheme(accent: Colors.cyan),
                strings: const AppStrings('en'),
                assetsRoot: '/unused',
                child: LauncherStyleScope(
                  unit: metrics.scale,
                  child: TileRow(
                    entries: entries,
                    selectedIndex: selected,
                    metrics: metrics,
                    focused: false,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        return tester.getRect(find.byType(SelectedTitle));
      }

      testWidgets('short title left-aligned to the visible row edge', (
        tester,
      ) async {
        final entries = [for (var i = 0; i < 3; i++) _app('$i', 'Kodi')];
        final rect = await titleRect(tester, entries, 0);
        // The row starts at its margin, even when it does not fill the screen.
        expect(rect.left, closeTo(metrics.rowStart, 1));
      });

      testWidgets('title of the last tile stays in the safe area', (
        tester,
      ) async {
        final n = metrics.visibleTiles + 2;
        final entries = [
          for (var i = 0; i < n; i++) _app('$i', 'Application $i'),
        ];
        final rect = await titleRect(tester, entries, n - 1);
        expect(rect.left, closeTo(metrics.rowStart, 1));
        expect(rect.right, closeTo(screen.width - metrics.rowStart, 1));
      });

      testWidgets('very long title is ellipsised without overflow', (
        tester,
      ) async {
        final n = metrics.visibleTiles + 2;
        final short = await titleRect(tester, [
          for (var i = 0; i < n; i++) _app('$i', 'Kodi'),
        ], 0);
        final entries = [
          for (var i = 0; i < n; i++) _app('$i', 'Very long title ' * 20),
        ];
        final rect = await titleRect(tester, entries, 0);
        // Full-width band between the margins, left-aligned, on one line.
        expect(rect.left, closeTo(metrics.rowStart, 1));
        expect(rect.right, closeTo(screen.width - metrics.rowStart, 1));
        expect(rect.width, closeTo(screen.width - 2 * metrics.rowStart, 1));
        expect(rect.height, closeTo(short.height, 1));
        expect(
          rect.height,
          lessThanOrEqualTo(metrics.titleBandHeight - metrics.titleGap + .5),
        );
        final text = tester.widget<Text>(
          find.descendant(
            of: find.byType(SelectedTitle),
            matching: find.byType(Text),
          ),
        );
        expect(text.maxLines, 1);
        expect(text.overflow, TextOverflow.ellipsis);
      });

      testWidgets('short or long, the title ends the same gap above the '
          'tile', (tester) async {
        final short = await titleRect(tester, [_app('0', 'Kodi')], 0);
        final long = await titleRect(tester, [
          _app('0', 'Very long title ' * 20),
        ], 0);
        final bottom = metrics.titleBandHeight - metrics.titleGap;
        expect(short.bottom, closeTo(bottom, 1));
        expect(long.bottom, closeTo(bottom, 1));
        expect(metrics.titleGap, greaterThan(0));
      });
    });
  }
}
