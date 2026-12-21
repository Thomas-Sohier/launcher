import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_title_band.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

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

      testWidgets('short title centred on the first tile', (tester) async {
        final entries = [for (var i = 0; i < 3; i++) _app('$i', 'Kodi')];
        final rect = await titleRect(tester, entries, 0);
        expect(
          rect.center.dx,
          closeTo(metrics.rowStart + metrics.tileSize / 2, 1),
        );
      });

      testWidgets('title of the last tile stays in the safe area', (
        tester,
      ) async {
        final n = metrics.visibleTiles + 2;
        final entries = [
          for (var i = 0; i < n; i++) _app('$i', 'Application $i'),
        ];
        final rect = await titleRect(tester, entries, n - 1);
        expect(rect.right, lessThanOrEqualTo(screen.width - metrics.safeInset));
        expect(rect.left, greaterThanOrEqualTo(metrics.safeInset));
      });

      testWidgets('very long title is ellipsised without overflow', (
        tester,
      ) async {
        final entries = [_app('0', 'Very long title ' * 20)];
        final rect = await titleRect(tester, entries, 0);
        expect(rect.width, lessThanOrEqualTo(metrics.tileSize * 2.6 + .5));
        expect(rect.left, greaterThanOrEqualTo(metrics.safeInset));
      });
    });
  }
}
