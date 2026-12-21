import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/routes/route_containers.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

void main() {
  const one = MenuEntry(id: 'one', title: 'One', exec: 'one');
  const two = MenuEntry(id: 'two', title: 'Two', exec: 'two');
  const three = MenuEntry(id: 'three', title: 'Three', exec: 'three');

  Future<void> pumpHome(
    WidgetTester tester, {
    required GuideSessionState guideState,
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final controller = _SessionController(two);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWithValue(
            const Settings(showClock: false, language: 'fr'),
          ),
          sectionsProvider.overrideWithValue([
            const MenuSection(name: 'Apps', entries: [one, two, three]),
          ]),
          assetsRootProvider.overrideWithValue('/unused'),
          appControllerProvider.overrideWithValue(controller),
          lifecycleSnapshotProvider.overrideWithValue(
            AsyncData(
              LifecycleSnapshot(
                state: LifecycleState.paused,
                applicationId: two.id,
                title: two.title,
                guideState: guideState,
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: HomeContainer()),
      ),
    );
    await tester.pumpAndSettle();
  }

  double left(WidgetTester tester, MenuEntry entry) =>
      tester.getTopLeft(find.byKey(ValueKey(entry.id))).dx;

  testWidgets('the retained session leads the row with an indicator', (
    tester,
  ) async {
    await pumpHome(tester, guideState: GuideSessionState.retained);

    expect(left(tester, two), lessThan(left(tester, one)));
    expect(left(tester, one), lessThan(left(tester, three)));
    // Moved, not duplicated: the session tile replaces its own slot.
    expect(find.byKey(const ValueKey('two')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('retained-session-indicator')),
      findsOneWidget,
    );
    expect(find.text('En pause'), findsOneWidget);
    // A resumes it, whatever the cursor underneath was on.
    expect(find.text('Reprendre'), findsOneWidget);
    expect(find.text('Démarrer'), findsNothing);
  });

  testWidgets('away from the session tile, A starts (after asking)', (
    tester,
  ) async {
    await pumpHome(tester, guideState: GuideSessionState.retained);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeContainer)),
    );

    container.read(focusProvider.notifier).right();
    await tester.pumpAndSettle();

    expect(find.text('Démarrer'), findsOneWidget);
    expect(find.text('Reprendre'), findsNothing);
    // The session keeps its tile and its indicator.
    expect(
      find.byKey(const ValueKey('retained-session-indicator')),
      findsOneWidget,
    );
  });

  testWidgets('a running application keeps the plain row', (tester) async {
    await pumpHome(tester, guideState: GuideSessionState.closed);

    expect(left(tester, one), lessThan(left(tester, two)));
    expect(
      find.byKey(const ValueKey('retained-session-indicator')),
      findsNothing,
    );
    expect(find.text('Démarrer'), findsOneWidget);
  });
}

class _SessionController extends AppController {
  _SessionController(this.session)
    : super(
        compositor: _NoopSway(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  final CatalogApplication session;

  @override
  AppInstance? get active => AppInstance(
    entry: session,
    process: _NoProcess(),
    pid: 4242,
    pgid: 4242,
    state: LifecycleState.paused,
  );
}

class _NoProcess implements ProcessHandle {
  @override
  int get pid => 4242;

  @override
  Future<int> get exitCode => Completer<int>().future;
}

class _NoopSway implements CompositorPort {
  @override
  Stream<CompositorWindowEvent> get onWindow => const Stream.empty();

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async => null;

  @override
  Future<void> presentApplication(
    int windowId, {
    required bool fullscreen,
  }) async {}

  @override
  Future<void> adoptApplicationWindow(int windowId) async {}

  @override
  Future<void> showApplication(int? windowId) async {}

  @override
  Future<void> showLauncher() async {}

  @override
  Future<void> wakeDisplay() async {}

  @override
  Future<void> close() async {}
}
