import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/routes/route_containers.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

void main() {
  Future<void> pumpHome(
    WidgetTester tester, {
    Size size = const Size(1920, 1080),
    double uiScale = 1.0,
    List<CatalogSection>? sections,
  }) async {
    sections ??= [
      CatalogApplicationSection(
        name: 'Apps',
        entries: [
          const MenuEntry(
            id: 'one',
            title: 'One',
            exec: 'one',
          ).toCatalogApplication(),
        ],
      ),
    ];
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWithValue(
            Settings(
              statusBar: const StatusBarSettings(showClock: false),
              language: 'fr',
              uiScale: uiScale,
            ),
          ),
          sectionsProvider.overrideWithValue(sections),
          assetsRootProvider.overrideWithValue('/unused'),
          appControllerProvider.overrideWithValue(null),
          lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
        ],
        child: const MaterialApp(home: HomeContainer()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('A is labelled Start on a tile with X and Y hints', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.text('Démarrer'), findsOneWidget);
    expect(find.text('Reprendre'), findsNothing);
    expect(find.text('Options'), findsOneWidget);
    expect(find.text('Favori'), findsOneWidget);
  });

  testWidgets('home footer fits 1280x720 at 150 % without overflow', (
    tester,
  ) async {
    await pumpHome(
      tester,
      size: const Size(1280, 720),
      uiScale: 1.5,
      sections: [
        CatalogApplicationSection(
          name: 'Games',
          entries: [
            const MenuEntry(
              id: 'one',
              title: 'One',
              exec: 'one',
            ).toCatalogApplication(),
          ],
        ),
        CatalogApplicationSection(
          name: 'Emulation',
          entries: [
            const MenuEntry(
              id: 'two',
              title: 'Two',
              exec: 'two',
            ).toCatalogApplication(),
          ],
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Démarrer'), findsOneWidget);
    expect(find.text('Options'), findsOneWidget);
    expect(find.text('Favori'), findsOneWidget);
  });

  testWidgets(
    'library footer shows sort, search and active state at 1280x720 150%',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWithValue(
            const Settings(
              statusBar: StatusBarSettings(showClock: false),
              language: 'fr',
              uiScale: 1.5,
            ),
          ),
          sectionsProvider.overrideWithValue([
            CatalogApplicationSection(
              name: 'Games',
              entries: [
                const MenuEntry(
                  id: 'z',
                  title: 'Zelda',
                  exec: 'zelda',
                ).toCatalogApplication(),
                const MenuEntry(
                  id: 'm',
                  title: 'Mario',
                  exec: 'mario',
                ).toCatalogApplication(),
              ],
            ),
          ]),
          assetsRootProvider.overrideWithValue('/unused'),
          appControllerProvider.overrideWithValue(null),
          lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
        ],
      );
      addTearDown(container.dispose);
      container.read(allSoftwareProvider);
      final focus = container.read(focusProvider.notifier);
      focus.openLibrary();
      focus.cycleLibrarySort();
      focus.setLibraryQuery('zelda');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: HomeContainer()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Recherche'), findsOneWidget);
      expect(find.text('Tri'), findsOneWidget);
      expect(find.textContaining('A–Z'), findsOneWidget);
      expect(find.textContaining('« zelda »'), findsOneWidget);
    },
  );

  // The retained-session label is covered with the session tile, in
  // retained_session_tile_test.dart.
}
