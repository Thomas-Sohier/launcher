import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/routes/route_containers.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

void main() {
  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWithValue(
            const Settings(showClock: false, language: 'fr'),
          ),
          sectionsProvider.overrideWithValue([
            const MenuSection(
              name: 'Apps',
              entries: [MenuEntry(id: 'one', title: 'One', exec: 'one')],
            ),
          ]),
          assetsRootProvider.overrideWithValue('/unused'),
          appControllerProvider.overrideWithValue(null),
          lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
        ],
        child: const MaterialApp(home: HomeContainer()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('A is labelled Start on a tile', (tester) async {
    await pumpHome(tester);
    expect(find.text('Démarrer'), findsOneWidget);
    expect(find.text('Reprendre'), findsNothing);
  });

  // The retained-session label is covered with the session tile, in
  // retained_session_tile_test.dart.
}
