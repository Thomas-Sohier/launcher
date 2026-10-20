import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/routes/route_containers.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';

void main() {
  Future<void> pumpHome(
    WidgetTester tester,
    LifecycleSnapshot? snapshot,
  ) async {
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
          lifecycleSnapshotProvider.overrideWithValue(AsyncData(snapshot)),
        ],
        child: const MaterialApp(home: HomeContainer()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('A is labelled Start on a tile', (tester) async {
    await pumpHome(tester, null);
    expect(find.text('Démarrer'), findsOneWidget);
    expect(find.text('Reprendre'), findsNothing);
  });

  testWidgets('A is labelled Resume while a session is retained', (
    tester,
  ) async {
    await pumpHome(
      tester,
      const LifecycleSnapshot(
        state: LifecycleState.running,
        applicationId: 'one',
        title: 'One',
        guideState: GuideSessionState.retained,
      ),
    );
    expect(find.text('Reprendre'), findsOneWidget);
    expect(find.text('Démarrer'), findsNothing);
  });
}
