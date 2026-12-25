import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/main.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_nav_state.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

void main() {
  testWidgets('keyboard navigates home, settings, learning and overlay', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The focus frame pulses forever; the accessibility setting freezes it
    // so pumpAndSettle can settle.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final input = ManualInputService();
    await input.start([]);
    input.setDevices(const [
      InputDeviceInfo(
        eventPath: 'manual:pad',
        name: 'Test Controller',
        isGamepad: true,
      ),
    ]);
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWith((ref) async {}),
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(null),
        compositorWarningProvider.overrideWithValue(null),
        settingsProvider.overrideWithValue(
          const Settings(statusBar: StatusBarSettings(showClock: false)),
        ),
        assetsRootProvider.overrideWithValue('/unused'),
        sectionsProvider.overrideWithValue([
          CatalogApplicationSection(
            name: 'First',
            entries: [
              const MenuEntry(
                id: 'one',
                title: 'One',
                exec: 'one',
              ).toCatalogApplication(),
              const MenuEntry(
                id: 'two',
                title: 'Two',
                exec: 'two',
              ).toCatalogApplication(),
              const MenuEntry(
                id: 'three',
                title: 'Three',
                exec: 'three',
              ).toCatalogApplication(),
            ],
          ),
          CatalogApplicationSection(name: 'Second', entries: const []),
        ]),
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
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(container.read(focusProvider).tileIndex, 1);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(container.read(focusProvider).tileIndex, 2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.pageDown);
    expect(container.read(focusProvider).sectionIndex, 1);
    await press(LogicalKeyboardKey.pageUp);
    expect(container.read(focusProvider).sectionIndex, 0);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await press(LogicalKeyboardKey.arrowRight);
    expect(container.read(focusProvider).tileIndex, 0);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    await press(LogicalKeyboardKey.arrowDown);
    expect(container.read(focusProvider).region, FocusRegion.dock);
    await press(LogicalKeyboardKey.arrowRight); // after Library
    await press(LogicalKeyboardKey.enter);
    expect(find.byType(ControllersPage), findsOneWidget);
    var rescans = 0;
    final devicesSubscription = input.onDevices.listen((_) => rescans++);
    addTearDown(devicesSubscription.cancel);
    input.sendKey(NavKey.x);
    await tester.pumpAndSettle();
    expect(rescans, 1);
    await press(LogicalKeyboardKey.backspace);
    expect(find.byType(ControllersPage), findsNothing);
    expect(container.read(focusProvider).selectedDock.name, 'controllers');
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.enter);
    expect(find.byType(SettingsPage), findsOneWidget);
    // Settings opens on Profile; the Guide row lives in Controllers.
    for (var i = 0; i < 6; i++) {
      await press(LogicalKeyboardKey.arrowDown);
    }
    await press(LogicalKeyboardKey.numpadEnter);
    expect(container.read(settingsNavProvider).onContent, isTrue);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.space);
    expect(input.learning, isTrue);
    await press(LogicalKeyboardKey.escape);
    expect(input.learning, isFalse);
    expect(container.read(settingsNavProvider).activity, const Browsing());
    await press(LogicalKeyboardKey.backspace);
    expect(container.read(settingsNavProvider).onContent, isFalse);
    await press(LogicalKeyboardKey.escape);
    expect(find.byType(SettingsPage), findsNothing);

    container.read(overlayProvider.notifier).show();
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.arrowDown);
    expect(container.read(overlayProvider), OverlayChoice.home);
    await press(LogicalKeyboardKey.arrowDown);
    // No session: nothing to switch to, the row is not there.
    expect(container.read(overlayProvider), OverlayChoice.gameProfile);
    await press(LogicalKeyboardKey.arrowDown);
    expect(container.read(overlayProvider), OverlayChoice.sleep);
    container.read(shellControllerProvider.notifier).openSettings();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);

    // Paramètres › Manettes › « Manettes connectées » ouvre la page.
    for (var i = 0; i < 6; i++) {
      await press(LogicalKeyboardKey.arrowDown);
    }
    expect(container.read(settingsNavProvider).category.title, 'Controllers');
    await press(LogicalKeyboardKey.numpadEnter);
    expect(container.read(settingsNavProvider).rowIndex, 1);
    await press(LogicalKeyboardKey.enter);
    expect(find.byType(ControllersPage), findsOneWidget);
    expect(find.byType(SettingsPage), findsNothing);
    await press(LogicalKeyboardKey.backspace);
    expect(find.byType(ControllersPage), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
