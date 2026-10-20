// Open-folder view: the row becomes a grid, the cursor moves by rows and the
// footer names the folder path.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/home/presentation/home_container.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/catalog_tile.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_grid.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';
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
        moonlightCatalogProvider.overrideWith((ref) async => const []),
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
        moonlightCatalogProvider.overrideWith((ref) async => const []),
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
    // No fourth row: the next press leaves for the dock.
    expect(focus.down(), isTrue);
    expect(container.read(focusProvider).region, FocusRegion.dock);

    expect(focus.up(), isTrue);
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
        moonlightCatalogProvider.overrideWith((ref) async => const []),
      ],
    );
    addTearDown(container.dispose);
    final focus = container.read(focusProvider.notifier);
    focus.setTilesPerRow(3);

    expect(focus.down(), isTrue);
    expect(container.read(focusProvider).region, FocusRegion.dock);
  });

  group('home', () {
    Future<ProviderContainer> pumpHome(WidgetTester tester) async {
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
            CatalogNodeSection(name: 'Accueil', entries: [_folder(12)]),
          ]),
          assetsRootProvider.overrideWithValue('/unused'),
          moonlightCatalogProvider.overrideWith((ref) async => const []),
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
      // The layout published the row length to the focus notifier.
      expect(container.read(focusProvider).tilesPerRow, geometry.gridColumns);
      // Smaller tiles than the row: two rows share the centre band.
      final tile = tester.widget<CatalogTile>(find.byType(CatalogTile).first);
      expect(tile.width, geometry.gridTileSize);
      expect(tile.height, geometry.gridTileHeight);
      expect(geometry.gridTileHeight, lessThan(geometry.tileHeight));
    });

    testWidgets('the grid scrolls by rows to keep the selection visible', (
      tester,
    ) async {
      final container = await pumpHome(tester);
      final focus = container.read(focusProvider.notifier);
      focus.openSelectedFolder();
      await tester.pumpAndSettle();

      // The grid starts on its first row.
      expect(find.byKey(const ValueKey('local:app-0')), findsOneWidget);

      for (var i = 0; i < 11; i++) {
        focus.right();
      }
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('local:app-11')), findsOneWidget);
      // Twelve tiles on five columns span three rows: the viewport keeps the
      // selection's row in view, so the first row scrolled out of the tree.
      expect(find.byKey(const ValueKey('local:app-0')), findsNothing);
      expect(find.byKey(const ValueKey('local:app-5')), findsOneWidget);

      // B goes back to the root and the row returns.
      focus.back();
      await tester.pumpAndSettle();
      expect(find.byType(TileRow), findsOneWidget);
      expect(find.byType(TileGrid), findsNothing);
      expect(find.text('Accueil'), findsOneWidget);
    });
  });
}
