// Nothing of the launcher works behind a game, and it is up to date when the
// player comes back.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/main.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/status_bar.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

class _Titles extends Notifier<List<String>> {
  @override
  List<String> build() => ['Old', 'Other'];

  void set(List<String> titles) => state = titles;
}

final _titles = NotifierProvider<_Titles, List<String>>(_Titles.new);

void main() {
  late DateTime now;
  late StreamController<LifecycleSnapshot?> lifecycle;
  late ProviderContainer container;

  Future<void> start(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    now = DateTime(2026, 12, 22, 15, 7);
    lifecycle = StreamController();
    addTearDown(lifecycle.close);
    final input = ManualInputService();
    await input.start([]);
    input.setDevices(const []);
    container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWith((ref) async {}),
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(null),
        lifecycleSnapshotProvider.overrideWith((ref) => lifecycle.stream),
        compositorWarningProvider.overrideWithValue(null),
        settingsProvider.overrideWithValue(
          const Settings(user: UserSettings(avatar: '/unused/me.gif')),
        ),
        assetsRootProvider.overrideWithValue('/unused'),
        clockProvider.overrideWithValue(() => now),
        catalogApplicationsProvider.overrideWithValue(const []),
        sectionsProvider.overrideWith(
          (ref) => [
            CatalogNodeSection(
              name: 'Apps',
              entries: [
                for (final title in ref.watch(_titles))
                  MenuEntry(
                    id: title,
                    title: title,
                    exec: title,
                  ).toCatalogApplication(),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await input.dispose();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const LauncherApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
  }

  Future<void> play(WidgetTester tester) async {
    lifecycle.add(
      const FollowedSession(
        state: LifecycleState.running,
        applicationId: 'game',
        title: 'Game',
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Finder clock(String text) =>
      find.descendant(of: find.byType(StatusBar), matching: find.text(text));

  testWidgets('no frame for ten minutes, then the right time', (tester) async {
    await start(tester);
    expect(clock('15:07'), findsOneWidget);

    // The clock does turn while the launcher is seen.
    now = now.add(const Duration(minutes: 1));
    await tester.binding.delayed(const Duration(minutes: 1));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(clock('15:08'), findsOneWidget);

    bool imagesMove() => TickerMode.valuesOf(
      tester.element(find.byType(Image, skipOffstage: false).first),
    ).enabled;
    expect(imagesMove(), isTrue);
    await play(tester);
    expect(imagesMove(), isFalse);
    for (var minute = 0; minute < 10; minute++) {
      now = now.add(const Duration(minutes: 1));
      await tester.binding.delayed(const Duration(minutes: 1));
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '$minute');
    }

    lifecycle.add(null);
    await tester.pump();
    await tester.pump();
    expect(clock('15:18'), findsOneWidget);
    expect(imagesMove(), isTrue);
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(clock('15:19'), findsOneWidget);
  });

  testWidgets('a catalogue changed behind the game is there on return', (
    tester,
  ) async {
    await start(tester);
    container.read(focusProvider.notifier).selectTile(1);
    await tester.pumpAndSettle();
    await play(tester);

    container.read(_titles.notifier).set(['New', 'Other', 'Last']);
    // A real change is drawn once, then nothing more.
    await tester.pumpAndSettle();
    await tester.binding.delayed(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);

    lifecycle.add(null);
    await tester.pumpAndSettle();
    expect(find.text('New'), findsWidgets);
    expect(find.text('Last'), findsWidgets);
    expect(container.read(focusProvider).selectedNode?.title, 'Other');
  });
}
