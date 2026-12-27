import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/catalog_tile.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

const _screen = Size(1920, 1080);

CatalogApplicationAdapter _app(
  String id, {
  String? badge,
  bool artwork = true,
}) => CatalogApplicationAdapter(
  namespace: 'test',
  sourceId: id,
  title: 'App $id',
  badge: badge,
  artwork: artwork ? Uri.parse('icons/$id.png') : null,
  launchSpec: ApplicationLaunchSpec(executable: id),
);

CatalogFolderNode _folder({
  required List<CatalogNode> children,
  String? badge,
}) => CatalogFolderNode(
  id: 'folder:test',
  title: 'PC local',
  badge: badge,
  children: children,
);

Widget _row(List<CatalogNode> entries) => MaterialApp(
  home: Scaffold(
    body: LauncherScope(
      theme: LauncherTheme(accent: Colors.cyan),
      strings: const AppStrings('en'),
      assetsRoot: '/unused',
      child: LauncherStyleScope(
        unit: ResponsiveMetrics.of(_screen).scale,
        child: TileRow(
          entries: entries,
          selectedIndex: 0,
          metrics: ResponsiveMetrics.of(_screen),
          focused: true,
        ),
      ),
    ),
  ),
);

void main() {
  /// Pins the window and freezes the endlessly pulsing focus frame.
  void sizeScreen(WidgetTester tester) {
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  testWidgets('a folder counts its children inside the preview grid', (
    tester,
  ) async {
    sizeScreen(tester);

    await tester.pumpWidget(
      _row([
        _folder(
          badge: '4',
          children: [_app('one'), _app('two'), _app('three'), _app('four')],
        ),
        _app('five', badge: 'STREAM'),
      ]),
    );

    final tile = find.byKey(const ValueKey('folder:test'));
    // Three artworks at most: the fourth cell carries the count, so no pill
    // sits on top of a thumbnail.
    expect(
      find.descendant(of: tile, matching: find.byType(Image)),
      findsNWidgets(3),
    );
    expect(find.descendant(of: tile, matching: find.text('4')), findsOneWidget);
    // No pill on an application's cover: the title band tells its source.
    expect(find.text('STREAM'), findsNothing);
  });

  testWidgets('a folder without artwork shows the glyph and its count', (
    tester,
  ) async {
    sizeScreen(tester);

    await tester.pumpWidget(
      _row([
        _folder(
          badge: '2',
          children: [_app('a', artwork: false), _app('b', artwork: false)],
        ),
      ]),
    );

    expect(find.byIcon(LucideIcons.folder), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('the badge is told in the band, not over the cover', (
    tester,
  ) async {
    sizeScreen(tester);
    await tester.pumpWidget(
      _row([
        _app('with a long streamed title', badge: 'STREAM', artwork: false),
      ]),
    );

    // The generated cover keeps its caption.
    expect(
      find.descendant(
        of: find.byType(CatalogTile),
        matching: find.text('App with a long streamed title'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('STREAM', findRichText: true), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(CatalogTile),
        matching: find.textContaining('STREAM'),
      ),
      findsNothing,
    );
  });
}
