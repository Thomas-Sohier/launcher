// The `animations` setting: saved like the other switches, applied to every
// view, and never in the way of the controller.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/main.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/presentation/home_container.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/catalog_tile.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/dock.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_container.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

const _panel = ValueKey('overlay-panel');

class _Config extends ConfigNotifier {
  _Config(this.settings);
  final Settings settings;
  final saved = <Settings>[];

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: settings, sections: const []);

  @override
  Future<void> saveSettings(Settings next) async {
    saved.add(next);
    state = AsyncData(LauncherConfig(settings: next, sections: const []));
  }
}

Future<ProviderContainer> _container(
  Settings settings, {
  Stream<LifecycleSnapshot?>? lifecycle,
}) async {
  final input = ManualInputService();
  await input.start([]);
  input.setDevices(const []);
  final container = ProviderContainer(
    overrides: [
      bootstrapProvider.overrideWith((ref) async {}),
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(null),
      if (lifecycle == null)
        lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null))
      else
        lifecycleSnapshotProvider.overrideWith((ref) => lifecycle),
      compositorWarningProvider.overrideWithValue(null),
      settingsProvider.overrideWithValue(settings),
      assetsRootProvider.overrideWithValue('/unused'),
      sectionsProvider.overrideWithValue([
        MenuSection(
          name: 'Apps',
          entries: [
            for (var i = 0; i < 6; i++)
              MenuEntry(id: '$i', title: 'App $i', exec: 'app$i'),
          ],
        ),
      ]),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await input.dispose();
  });
  return container;
}

void _screen(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1920, 1080)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<ProviderContainer> _app(
  WidgetTester tester, {
  required bool animations,
  Stream<LifecycleSnapshot?>? lifecycle,
}) async {
  _screen(tester);
  final container = await _container(
    Settings(
      statusBar: const StatusBarSettings(showClock: false),
      animations: animations,
    ),
    lifecycle: lifecycle,
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const LauncherApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Past every transition and the bounded focus pulse.
Future<void> _rest(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 8));
  await tester.pumpAndSettle();
}

Finder _tile(int i) => find.byWidgetPredicate(
  (w) => w is CatalogTile && w.entry.title == 'App $i',
);

/// Width on screen of each home tile over the width it is laid out at.
List<double> _tileScales(WidgetTester tester) => [
  for (var i = 0; i < 4; i++)
    tester.getRect(_tile(i)).width / tester.getSize(_tile(i)).width,
];

bool _animates(WidgetTester tester, Type type) =>
    !MediaQuery.disableAnimationsOf(tester.element(find.byType(type).first));

void main() {
  test('animations are on by default and survive the config file', () {
    expect(const Settings().animations, isTrue);
    expect(Settings.fromMap(const {}).animations, isTrue);
    expect(Settings.fromMap(const {'animations': false}).animations, isFalse);
    const off = Settings(animations: false);
    expect(Settings.fromMap(off.toMap()), off);
    expect(off, isNot(const Settings()));
  });

  test('A on the Animations row flips it at once and saves it', () async {
    final config = _Config(const Settings());
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(() => config),
        assetsRootProvider.overrideWithValue('/unused'),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    final shell = container.read(shellControllerProvider.notifier)
      ..openSettings();
    final category = kSettingsSchema.indexWhere((c) => c.title == 'Appearance');
    final row = kSettingsSchema[category].rows.indexWhere(
      (r) => r.label == 'Animations',
    );
    final nav = container.read(settingsNavProvider.notifier)
      ..selectCategory(category)
      ..intoContent();
    nav.selectRow(row);

    shell.navigate(NavKey.a);
    await pumpEventQueue();

    expect(config.saved.single.animations, isFalse);
    expect(container.read(settingsNavProvider).editValue, isNull);
  });

  group('the setting reaches', () {
    for (final (animations, system, expected) in [
      (true, false, true),
      (false, false, false),
      (true, true, false),
    ]) {
      testWidgets('both views: setting $animations, system flag $system', (
        tester,
      ) async {
        if (system) {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        final container = await _app(tester, animations: animations);
        expect(_animates(tester, HomeContainer), expected);

        // The Guide window is a view of its own, with its own root.
        container.read(overlayProvider.notifier).show();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const GuideWindowContent(),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(_animates(tester, OverlayMenu), expected);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  testWidgets('the Guide window still draws once its menu is closed', (
    tester,
  ) async {
    final container = await _app(tester, animations: true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const GuideWindowContent(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(OverlayMenu), findsNothing);
    // Not fully transparent: the engine would skip it, and the window would
    // keep the picture of the menu.
    expect(LauncherColors.surfaceTrace.a, greaterThan(0));
    expect(
      find.byType(SurfaceTrace),
      paints..rect(color: LauncherColors.surfaceTrace),
    );
    await tester.pumpWidget(const SizedBox());
  });

  group('animations off: one frame gives the end state', () {
    testWidgets('home cursor', (tester) async {
      final container = await _app(tester, animations: false);
      container.read(shellControllerProvider.notifier).navigate(NavKey.right);
      await tester.pump();
      expect(_tileScales(tester), [1, closeTo(1.04, 1e-9), 1, 1]);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a modal opens and closes', (tester) async {
      final container = await _app(tester, animations: false);
      container.read(overlayProvider.notifier).show();
      await tester.pump();
      expect(tester.getRect(find.byKey(_panel)).left, 0);
      container.read(overlayProvider.notifier).hide();
      await tester.pump();
      expect(find.byKey(_panel), findsNothing);
    });

    testWidgets('settings and back', (tester) async {
      final container = await _app(tester, animations: false);
      final shell = container.read(shellControllerProvider.notifier);
      shell.openSettings();
      await tester.pump();
      await tester.pump();
      expect(find.byType(HomeContainer), findsNothing);
      expect(tester.getTopLeft(find.byType(SettingsContainer)), Offset.zero);

      // Down the Appearance category to its last row: the list is there at once.
      shell.navigate(NavKey.down);
      shell.navigate(NavKey.a);
      expect(container.read(settingsNavProvider).category.title, 'Appearance');
      for (var i = 0; i < 8; i++) {
        shell.navigate(NavKey.down);
      }
      await tester.pump();
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);

      shell.leaveSettings();
      await tester.pump();
      await tester.pump();
      expect(find.byType(SettingsContainer), findsNothing);
    });
  });

  group('animations on', () {
    testWidgets('keys act during a page transition', (tester) async {
      final container = await _app(tester, animations: true);
      final shell = container.read(shellControllerProvider.notifier);
      shell.openControllers();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(ControllersPage), findsOneWidget);
      expect(find.byType(HomeContainer), findsOneWidget, reason: 'mid way');

      shell.navigate(NavKey.b);
      await tester.pump(const Duration(milliseconds: 60));
      shell.openSettings();
      await tester.pump(const Duration(milliseconds: 60));
      shell
        ..navigate(NavKey.down)
        ..navigate(NavKey.a);
      expect(container.read(settingsNavProvider).categoryIndex, 1);
      expect(container.read(settingsNavProvider).onContent, isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(HomeContainer), findsNothing);
      expect(find.byType(SettingsContainer), findsOneWidget);
    });

    testWidgets('a category slides in from its side, a sub-page from the '
        'right and back', (tester) async {
      final container = await _app(tester, animations: true);
      final shell = container.read(shellControllerProvider.notifier);
      shell.openSettings();
      await tester.pumpAndSettle();
      Offset at(String text) => tester.getTopLeft(find.text(text).last);
      Future<Offset> midway(String text) async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        final moving = at(text);
        await tester.pumpAndSettle();
        return moving - at(text);
      }

      final libraryIndex = kSettingsSchema.indexWhere(
        (c) => c.title == 'Library',
      );
      container.read(settingsNavProvider.notifier).selectCategory(libraryIndex);
      final library = await midway('Automatic sources');
      expect((library.dx, library.dy > 0), (0, true));

      container.read(settingsNavProvider.notifier).openGameFolders();
      final folders = await midway('Add a folder…');
      expect((folders.dx > 0, folders.dy), (true, 0));

      shell.navigate(NavKey.b);
      final back = await midway('Automatic sources');
      expect((back.dx < 0, back.dy), (true, 0));
    });

    testWidgets('a held direction ends on the right tile, alone lifted', (
      tester,
    ) async {
      final container = await _app(tester, animations: true);
      final shell = container.read(shellControllerProvider.notifier);
      // Faster than the lift: every move interrupts the one before.
      for (final key in [
        NavKey.right,
        NavKey.right,
        NavKey.right,
        NavKey.left,
      ]) {
        shell.navigate(key);
        await tester.pump(const Duration(milliseconds: 45));
      }
      await tester.pumpAndSettle();
      expect(container.read(focusProvider).tileIndex, 2);
      final scales = _tileScales(tester);
      expect(scales[2], closeTo(1.04, 1e-9));
      for (final i in [0, 1, 3]) {
        expect(scales[i], closeTo(1, 1e-9), reason: 'tile $i');
      }
    });

    testWidgets('A presses the focused dock button and it comes back', (
      tester,
    ) async {
      final container = await _app(tester, animations: true);
      final shell = container.read(shellControllerProvider.notifier)
        ..navigate(NavKey.down)
        ..navigate(NavKey.right)
        ..navigate(NavKey.right)
        ..navigate(NavKey.right);
      await tester.pumpAndSettle();
      // The dock ends on Power: A opens its menu over the pressed button.
      final icon = find.descendant(
        of: find.byType(Dock),
        matching: find.byIcon(Icons.power_settings_new_rounded),
      );
      final lifted = tester.getRect(icon).width;
      shell.navigate(NavKey.a);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.getRect(icon).width, lessThan(lifted));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getRect(icon).width, closeTo(lifted, 1e-9));
    });

    testWidgets('the edge nudges the tile and it comes back', (tester) async {
      final container = await _app(tester, animations: true);
      double left() => tester.getRect(_tile(0)).left;
      final rest = left();
      container.read(shellControllerProvider.notifier).navigate(NavKey.left);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(left(), lessThan(rest));
      await tester.pump(const Duration(milliseconds: 300));
      expect(left(), closeTo(rest, 1e-9));
    });
  });

  testWidgets('an idle home, settings and open menu schedule no frame', (
    tester,
  ) async {
    final container = await _app(tester, animations: true);
    final shell = container.read(shellControllerProvider.notifier);
    void idle(String where) =>
        expect(tester.binding.hasScheduledFrame, isFalse, reason: where);

    shell
      ..navigate(NavKey.right)
      ..navigate(NavKey.a);
    await _rest(tester);
    idle('home');

    shell.openSettings();
    await tester.pumpAndSettle();
    shell
      ..navigate(NavKey.down)
      ..navigate(NavKey.a)
      ..navigate(NavKey.down);
    await _rest(tester);
    idle('settings');

    shell.leaveSettings();
    await tester.pumpAndSettle();
    container.read(overlayProvider.notifier).show();
    await _rest(tester);
    idle('menu');
  });

  testWidgets('a game on screen leaves nothing animating behind it', (
    tester,
  ) async {
    final events = StreamController<LifecycleSnapshot?>();
    addTearDown(events.close);
    final container = await _app(
      tester,
      animations: true,
      lifecycle: events.stream,
    );
    // Read ahead: first watched from the notice's build, this test's catalogue
    // would notify the scope mid-build.
    final catalog = container.listen(catalogApplicationsProvider, (_, _) {});
    addTearDown(catalog.close);
    for (final state in [LifecycleState.starting, LifecycleState.running]) {
      events.add(
        LifecycleSnapshot(
          state: state,
          applicationId: '0',
          title: 'App 0',
          launching: true,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump(const Duration(seconds: 30));
    // The frame that puts the bar at rest.
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
