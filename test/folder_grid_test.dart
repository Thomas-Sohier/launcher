// Open-folder view: the row becomes a grid, the cursor moves by rows and the
// footer names the folder path.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/home/presentation/home_container.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/catalog_tile.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/dock.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_grid.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';

const _screen = Size(1920, 1080);

CatalogApplicationAdapter _app(int index) => CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: 'app-$index',
  source: const CatalogSource(kind: CatalogSourceKind.local),
  title: 'App $index',
  launchSpec: ApplicationLaunchSpec(executable: 'app-$index'),
);

CatalogFolderNode _folder(int count) => CatalogFolderNode(
  id: 'folder:local',
  title: 'PC local',
  badge: '$count',
  children: [for (var i = 0; i < count; i++) _app(i)],
);

/// Stands in for the lifecycle: the test decides when a session is retained.
class _Session extends Notifier<CatalogApplication?> {
  @override
  CatalogApplication? build() => null;

  void set(CatalogApplication? session) => state = session;
}

final _session = NotifierProvider<_Session, CatalogApplication?>(_Session.new);

void main() {
  final geometry = ResponsiveMetrics.of(_screen);

  test('a retained session shifts the root row, not the folder ids', () {
    final folder = _folder(3);
    final kept = _app(9);
    final container = ProviderContainer(
      overrides: [
        sectionsProvider.overrideWithValue([
          CatalogNodeSection(name: 'Accueil', entries: [_app(7), folder]),
        ]),
        retainedSessionProvider.overrideWith((ref) => ref.watch(_session)),
      ],
    );
    addTearDown(container.dispose);
    final focus = container.read(focusProvider.notifier);

    // Inside the folder when the session arrives: the cursor goes to it.
    focus.right();
    focus.openSelectedFolder();
    container.read(_session.notifier).set(kept);
    var state = container.read(focusProvider);
    expect(state.isFolderOpen, isFalse);
    expect(state.selectedNode?.id, kept.id);

    // Back out of the folder: the cursor lands on the folder itself, one
    // tile further right than without the session.
    focus.right();
    focus.right();
    focus.openSelectedFolder();
    expect(container.read(focusProvider).currentEntries, folder.children);
    focus.back();
    state = container.read(focusProvider);
    expect(state.selectedNode?.id, folder.id);
    expect(state.tileIndex, 2);

    // The session goes: the cursor stays on the same tile.
    container.read(_session.notifier).set(null);
    state = container.read(focusProvider);
    expect(state.selectedNode?.id, folder.id);
    expect(state.tileIndex, 1);
  });

  test('the breadcrumb names the section and every folder below it', () {
    final folder = _folder(3);
    final state = FocusState(
      sections: [
        CatalogNodeSection(name: 'Accueil', entries: [folder]),
      ],
      folderPath: const ['folder:local'],
    );
    expect(state.breadcrumb, ['Accueil', 'PC local']);
    expect(state.isFolderOpen, isTrue);

    final root = FocusState(
      sections: [
        CatalogNodeSection(name: 'Accueil', entries: [folder]),
      ],
    );
    expect(root.breadcrumb, isEmpty);
    expect(root.isFolderOpen, isFalse);
  });

  test('down/up move by whole rows inside a folder', () {
    final folder = _folder(8);
    final container = ProviderContainer(
      overrides: [
        sectionsProvider.overrideWithValue([
          CatalogNodeSection(name: 'Accueil', entries: [folder]),
        ]),
      ],
    );
    addTearDown(container.dispose);
    final focus = container.read(focusProvider.notifier);

    focus.openSelectedFolder();
    focus.setTilesPerRow(3);
    expect(container.read(focusProvider).tileIndex, 0);

    expect(focus.down(), isTrue);
    expect(container.read(focusProvider).tileIndex, 3);
    expect(focus.down(), isTrue);
    expect(container.read(focusProvider).tileIndex, 6);
    // No fourth row: the dock is hidden in a folder, so down is a stop.
    expect(focus.down(), isFalse);
    expect(container.read(focusProvider).region, FocusRegion.tiles);
    expect(container.read(focusProvider).tileIndex, 6);

    expect(focus.up(), isTrue);
    expect(container.read(focusProvider).tileIndex, 3);
    expect(focus.up(), isTrue);
    expect(container.read(focusProvider).tileIndex, 0);
    // Already on the first row.
    expect(focus.up(), isFalse);
  });

  test('outside a folder down still goes straight to the dock', () {
    final container = ProviderContainer(
      overrides: [
        sectionsProvider.overrideWithValue([
          CatalogNodeSection(name: 'Accueil', entries: [_folder(8)]),
        ]),
      ],
    );
    addTearDown(container.dispose);
    final focus = container.read(focusProvider.notifier);
    focus.setTilesPerRow(3);

    expect(focus.down(), isTrue);
    expect(container.read(focusProvider).region, FocusRegion.dock);
  });

  test('grid columns fill the row at any width', () {
    for (final width in [1074.0, 1612.0, 2400.0, 3000.0, 80.0]) {
      final grid = ResponsiveMetrics.fitGrid(
        available: width,
        tile: 250,
        gap: 16,
      );
      expect(grid.columns, greaterThanOrEqualTo(1));
      expect(
        grid.columns * grid.width + (grid.columns - 1) * 16,
        closeTo(width, 1e-9),
      );
      // Never wider than the target (the height follows the width and must
      // keep three rows in the band), and at most one column's worth smaller.
      expect(grid.width, lessThanOrEqualTo(250 + 1e-9));
      // The fewest such columns: one less would need wider tiles.
      if (grid.columns > 1) {
        expect((grid.columns - 1) * (250 + 16) - 16, lessThan(width));
      }
    }
    expect(
      ResponsiveMetrics.fitGrid(available: 1612, tile: 250, gap: 16).columns,
      7,
    );
    expect(
      ResponsiveMetrics.fitGrid(available: 3000, tile: 250, gap: 16).columns,
      12,
    );
    expect(
      ResponsiveMetrics.fitGrid(available: 80, tile: 250, gap: 16).columns,
      1,
    );
  });

  test(
    'the grid fills the row from 1280x720 to 3440x1440, at any ui scale',
    () {
      for (final size in const [
        Size(1280, 720),
        Size(1920, 1080),
        Size(2560, 1600),
        Size(3440, 1440),
      ]) {
        for (final uiScale in [.75, 1.0, 1.5]) {
          final m = ResponsiveMetrics.of(size, uiScale: uiScale);
          expect(
            m.gridColumns * m.gridTileWidth + (m.gridColumns - 1) * m.gridGap,
            closeTo(size.width - 2 * m.rowStart, 1e-6),
            reason: '$size × $uiScale',
          );
          // The grid tiles keep the configured aspect ratio.
          for (final ratio in [1.0, 16 / 9, 4 / 3]) {
            final r = ResponsiveMetrics.of(
              size,
              uiScale: uiScale,
              tileAspectRatio: ratio,
            );
            expect(
              r.gridTileWidth / r.gridTileHeight,
              closeTo(ratio, 1e-9),
              reason: '$size × $uiScale @ $ratio',
            );
            expect(r.gridTileWidth, lessThanOrEqualTo(r.gridTileSize + 1e-9));
          }
        }
      }
    },
  );

  group('home', () {
    Future<ProviderContainer> pumpHome(
      WidgetTester tester, {
      int tiles = 12,
    }) async {
      tester.view
        ..physicalSize = _screen
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWithValue(
            const Settings(showClock: false, userName: 'Kiosk'),
          ),
          sectionsProvider.overrideWithValue([
            CatalogNodeSection(name: 'Accueil', entries: [_folder(tiles)]),
          ]),
          assetsRootProvider.overrideWithValue('/unused'),
          appControllerProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: HomeContainer()),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('opening a folder swaps the row for a grid', (tester) async {
      final container = await pumpHome(tester);
      expect(find.byType(TileRow), findsOneWidget);
      expect(find.byType(TileGrid), findsNothing);

      container.read(focusProvider.notifier).openSelectedFolder();
      await tester.pumpAndSettle();

      expect(find.byType(TileGrid), findsOneWidget);
      expect(find.byType(TileRow), findsNothing);
      // The footer names the path instead of the mere section.
      expect(find.text('Accueil › PC local'), findsOneWidget);
      // The dock gives its place to the grid, and comes back with the row.
      expect(find.byType(Dock), findsNothing);
      // The layout published the row length to the focus notifier.
      expect(container.read(focusProvider).tilesPerRow, geometry.gridColumns);
      // Smaller tiles than the row, filling the whole usable width.
      final tile = tester.widget<CatalogTile>(find.byType(CatalogTile).first);
      expect(tile.width, geometry.gridTileWidth);
      expect(
        geometry.gridColumns * geometry.gridTileWidth +
            (geometry.gridColumns - 1) * geometry.gridGap,
        closeTo(_screen.width - 2 * geometry.rowStart, 1e-6),
      );
      expect(tile.height, geometry.gridTileHeight);
      expect(geometry.gridTileHeight, lessThan(geometry.tileHeight));
    });

    testWidgets('the grid scrolls by rows to keep the selection visible', (
      tester,
    ) async {
      final container = await pumpHome(tester, tiles: 25);
      final focus = container.read(focusProvider.notifier);
      focus.openSelectedFolder();
      await tester.pumpAndSettle();

      // The grid starts on its first row.
      expect(find.byKey(const ValueKey('local:app-0')), findsOneWidget);

      for (var i = 0; i < 24; i++) {
        focus.right();
      }
      await tester.pumpAndSettle();

      final columns = geometry.gridColumns;
      expect(columns * 3, lessThan(25));
      expect(find.byKey(const ValueKey('local:app-24')), findsOneWidget);
      // More tiles than three rows hold: the viewport keeps the selection's
      // row in view, so the first row scrolled out of the tree.
      expect(find.byKey(const ValueKey('local:app-0')), findsNothing);
      expect(find.byKey(ValueKey('local:app-$columns')), findsOneWidget);

      // B goes back to the root and the row returns.
      focus.back();
      await tester.pumpAndSettle();
      expect(find.byType(TileRow), findsOneWidget);
      expect(find.byType(TileGrid), findsNothing);
      expect(find.byType(Dock), findsOneWidget);
      expect(find.text('Accueil'), findsOneWidget);
    });
  });
}
