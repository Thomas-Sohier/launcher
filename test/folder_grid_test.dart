// Open-folder view: the row becomes a grid, the cursor moves by rows and the
// footer names the folder path.

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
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
  source: const CatalogSource(kind: CatalogSourceKind.manual),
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

  test('down on an incomplete last row snaps to the last item', () {
    // 8 items in 3 columns: [0, 1, 2], [3, 4, 5], [6, 7].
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
    focus.right();
    focus.right(); // index 2 (row 0, col 2)
    expect(focus.down(), isTrue);
    expect(container.read(focusProvider).tileIndex, 5); // row 1, col 2
    expect(focus.down(), isTrue);
    expect(container.read(focusProvider).tileIndex, 7); // snaps to last item
    expect(focus.down(), isFalse);
    expect(container.read(focusProvider).tileIndex, 7);
  });

  test('another section closes the folder open in this one', () {
    final container = ProviderContainer(
      overrides: [
        sectionsProvider.overrideWithValue([
          CatalogNodeSection(name: 'Accueil', entries: [_folder(8)]),
          CatalogNodeSection(name: 'Steam', entries: _folder(3).children),
        ]),
      ],
    );
    addTearDown(container.dispose);
    final focus = container.read(focusProvider.notifier);
    for (final change in [
      focus.nextSection,
      focus.previousSection,
      () => focus.selectSection(1),
    ]) {
      focus.selectSection(0);
      expect(focus.openSelectedFolder(), isTrue);
      expect(change(), isTrue);
      final state = container.read(focusProvider);
      expect((state.sectionIndex, state.isFolderOpen), (1, false));
      expect(state.currentEntries, hasLength(3));
    }
  });

  test('back from the root dock returns focus to the tiles', () {
    final container = ProviderContainer(
      overrides: [
        sectionsProvider.overrideWithValue([
          CatalogNodeSection(name: 'Accueil', entries: [_folder(8)]),
        ]),
      ],
    );
    addTearDown(container.dispose);
    final focus = container.read(focusProvider.notifier);

    expect(focus.back(), isFalse);
    expect(focus.down(), isTrue);
    expect(container.read(focusProvider).region, FocusRegion.dock);

    expect(focus.back(), isTrue);
    expect(container.read(focusProvider).region, FocusRegion.tiles);
    expect(focus.back(), isFalse);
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

  test('grid_columns tiles fill the row, at the tile ratio, from 1280x720 to '
      '3440x1440, at any ui scale', () {
    for (final size in const [
      Size(1280, 720),
      Size(1920, 1080),
      Size(2560, 1600),
      Size(3440, 1440),
    ]) {
      for (final uiScale in [.75, 1.0, 1.5]) {
        for (final columns in [3, 5, 10]) {
          for (final ratio in [1.0, 16 / 9, 4 / 3]) {
            final m = ResponsiveMetrics.of(
              size,
              uiScale: uiScale,
              tileAspectRatio: ratio,
              gridColumns: columns,
            );
            final reason = '$size × $uiScale, $columns @ $ratio';
            expect(m.gridColumns, greaterThanOrEqualTo(columns));
            // The tiles keep the configured aspect ratio.
            expect(
              m.gridTileWidth / m.gridTileHeight,
              closeTo(ratio, 1e-9),
              reason: reason,
            );
            final width =
                m.gridColumns * m.gridTileWidth +
                (m.gridColumns - 1) * m.gridColumnGap;
            final available = size.width - 2 * m.rowStart;
            // Always margin to margin, never by tearing the columns apart.
            expect(width, closeTo(available, 1e-6), reason: reason);
            expect(
              m.gridColumnGap,
              inInclusiveRange(
                m.gridGap - 1e-6,
                math.max(3 * m.gridGap, m.gridTileWidth * .5),
              ),
              reason: reason,
            );
            expect(m.gridVisibleRows, greaterThanOrEqualTo(1));
          }
        }
      }
    }
  });

  test('five columns: two rows, margin to margin at 1080p', () {
    final m = ResponsiveMetrics.of(_screen, gridColumns: 5);
    expect(m.gridVisibleRows, 2);
    expect(
      m.gridColumns * m.gridTileWidth + (m.gridColumns - 1) * m.gridColumnGap,
      closeTo(_screen.width - 2 * m.rowStart, 1e-6),
    );
    expect(m.gridColumnGap, greaterThanOrEqualTo(m.gridGap));
    // Whole rows, clear of the footer.
    expect(m.gridViewportHeight, lessThan(m.centerHeight - m.titleBandHeight));
  });

  test(
    'five portrait tiles on a TV at 130 %: two whole rows fill the height',
    () {
      final m = ResponsiveMetrics.of(
        _screen,
        uiScale: 1.3,
        tileAspectRatio: .75,
        gridColumns: 5,
      );
      expect(m.gridVisibleRows, 2);
      final free = m.centerHeight - m.titleBandHeight - m.gridViewportHeight;
      expect(free, inInclusiveRange(0, m.gridGap + 1e-6));
      // The width the tiles gave up takes a sixth column.
      expect(m.gridColumns, 6);
      expect(
        m.gridColumns * m.gridTileWidth + (m.gridColumns - 1) * m.gridColumnGap,
        closeTo(_screen.width - 2 * m.rowStart, 1e-6),
      );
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
            const Settings(statusBar: StatusBarSettings(showClock: false)),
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
      // Smaller tiles than the row, as many across.
      final tile = tester.widget<CatalogTile>(find.byType(CatalogTile).first);
      expect(tile.width, geometry.gridTileWidth);
      expect(
        geometry.gridColumns * geometry.gridTileWidth +
            (geometry.gridColumns - 1) * geometry.gridColumnGap,
        closeTo(_screen.width - 2 * geometry.rowStart, 1e-6),
      );
      expect(tile.height, geometry.gridTileHeight);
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

      expect(geometry.gridColumns * geometry.gridVisibleRows, lessThan(25));
      expect(find.byKey(const ValueKey('local:app-24')), findsOneWidget);
      // More tiles than the visible rows hold: the viewport keeps the
      // selection's row in view, so the first row scrolled out of the tree.
      expect(find.byKey(const ValueKey('local:app-0')), findsNothing);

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
