import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/main.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

class _RecordingPower implements PowerPort {
  final List<PowerAction> executed = [];

  @override
  Future<void> execute(PowerAction action) async => executed.add(action);
}

void main() {
  testWidgets('the dock Power button opens a modal menu and runs the action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    // Starts at zero: the very first press must not be taken for a double one.
    var elapsed = Duration.zero;

    final input = ManualInputService();
    await input.start([]);
    input.setDevices(const []);
    final power = _RecordingPower();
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
            ],
          ),
        ]),
        powerPortProvider.overrideWithValue(power),
        monotonicClockProvider.overrideWithValue(() => elapsed),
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

    // Tiles → dock, then right three times to reach the Power button.
    await press(LogicalKeyboardKey.arrowDown);
    expect(container.read(focusProvider).region, FocusRegion.dock);
    expect(container.read(focusProvider).selectedDock, DockAction.library);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.arrowRight);
    expect(container.read(focusProvider).selectedDock, DockAction.power);

    await press(LogicalKeyboardKey.enter);
    expect(container.read(powerMenuProvider), PowerAction.sleep);
    expect(find.byType(PowerMenu), findsOneWidget);
    expect(power.executed, isEmpty);

    // Highlight moves in the menu only: the dock keeps its own selection.
    await press(LogicalKeyboardKey.arrowDown);
    expect(container.read(powerMenuProvider), PowerAction.restart);
    expect(container.read(focusProvider).selectedDock, DockAction.power);

    // B / Escape closes without executing anything.
    await press(LogicalKeyboardKey.escape);
    expect(container.read(powerMenuProvider), isNull);
    expect(power.executed, isEmpty);

    // The dock confirm is throttled against gamepad double-clicks.
    await press(LogicalKeyboardKey.enter);
    expect(container.read(powerMenuProvider), isNull);
    elapsed += const Duration(milliseconds: 350);
    await press(LogicalKeyboardKey.enter);
    expect(container.read(powerMenuProvider), PowerAction.sleep);

    // Power off is reachable by wrapping upwards; A asks first, and the
    // machine only goes down from the confirm row.
    await press(LogicalKeyboardKey.arrowUp);
    expect(container.read(powerMenuProvider), PowerAction.powerOff);
    await press(LogicalKeyboardKey.numpadEnter);
    expect(container.read(powerMenuProvider), isNull);
    expect(container.read(powerConfirmProvider)?.action, PowerAction.powerOff);
    expect(power.executed, isEmpty);

    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.numpadEnter);
    expect(power.executed, [PowerAction.powerOff]);
    expect(container.read(powerConfirmProvider), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
