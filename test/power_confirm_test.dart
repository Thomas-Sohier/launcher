import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/power/presentation/power_confirm_dialog.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Records what reached the system instead of the real port.
class _RecordingPower implements PowerPort {
  final List<PowerAction> executed = [];
  bool refuses = false;

  @override
  Future<void> execute(PowerAction action) async {
    executed.add(action);
    if (refuses) throw PowerExecutionException(action, 'denied');
  }
}

void main() {
  group('PowerConfirmState', () {
    test('opens on Cancel and wraps in both directions', () {
      const prompt = PowerConfirmState(PowerAction.powerOff);
      expect(prompt.selected, PowerConfirmChoice.cancel);
      expect(prompt.moved(1).selected, PowerConfirmChoice.confirm);
      expect(prompt.moved(-1).selected, PowerConfirmChoice.confirm);
      expect(prompt.moved(2), prompt);
      expect(prompt.isPowerOff, isTrue);
      expect(const PowerConfirmState(PowerAction.restart).isPowerOff, isFalse);
    });

    test('only the destructive actions ask', () {
      expect(PowerAction.sleep.needsConfirmation, isFalse);
      expect(PowerAction.restart.needsConfirmation, isTrue);
      expect(PowerAction.powerOff.needsConfirmation, isTrue);
    });
  });

  group('the Power menu asks before stopping the machine', () {
    Future<(ProviderContainer, _RecordingPower)> setUp() async {
      final input = ManualInputService();
      await input.start([]);
      final power = _RecordingPower();
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(null),
          lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
          compositorWarningProvider.overrideWithValue(null),
          settingsProvider.overrideWithValue(
            const Settings(statusBar: StatusBarSettings(showClock: false)),
          ),
          assetsRootProvider.overrideWithValue('/unused'),
          sectionsProvider.overrideWithValue(const []),
          powerPortProvider.overrideWithValue(power),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(input.dispose);
      container.read(shellControllerProvider.notifier);
      return (container, power);
    }

    test('A on Power off opens the prompt and runs nothing', () async {
      final (container, power) = await setUp();
      final shell = container.read(shellControllerProvider.notifier);
      final modal = container.read(modalProvider.notifier);

      modal.show(const PowerMenuState(PowerAction.powerOff));
      shell.navigate(NavKey.a);

      expect(
        container.read(powerConfirmProvider)?.action,
        PowerAction.powerOff,
      );
      expect(power.executed, isEmpty);

      // A on the default row (Cancel) goes back to the menu, on the same
      // action, still doing nothing.
      shell.navigate(NavKey.a);
      expect(
        container.read(modalProvider),
        const PowerMenuState(PowerAction.powerOff),
      );
      expect(power.executed, isEmpty);
    });

    test('B goes back to the menu, then closes it', () async {
      final (container, power) = await setUp();
      final shell = container.read(shellControllerProvider.notifier);

      container
          .read(modalProvider.notifier)
          .show(const PowerConfirmState(PowerAction.restart));
      shell.navigate(NavKey.down);
      expect(
        container.read(powerConfirmProvider)?.selected,
        PowerConfirmChoice.confirm,
      );

      shell.navigate(NavKey.b);
      expect(
        container.read(modalProvider),
        const PowerMenuState(PowerAction.restart),
      );
      shell.navigate(NavKey.b);
      expect(container.read(modalProvider), isNull);
      expect(power.executed, isEmpty);
    });

    test('choosing the confirm row runs the action once', () async {
      final (container, power) = await setUp();
      final shell = container.read(shellControllerProvider.notifier);

      container
          .read(modalProvider.notifier)
          .show(const PowerConfirmState(PowerAction.powerOff));
      shell.navigate(NavKey.down);
      shell.navigate(NavKey.a);

      expect(power.executed, [PowerAction.powerOff]);
      expect(container.read(modalProvider), isNull);
    });

    test('sleep runs right away', () async {
      final (container, power) = await setUp();
      final shell = container.read(shellControllerProvider.notifier);

      container.read(modalProvider.notifier).show(const PowerMenuState());
      shell.navigate(NavKey.a);

      expect(power.executed, [PowerAction.sleep]);
      expect(container.read(modalProvider), isNull);
    });
  });

  test('a refused action is reported as an error', () async {
    final input = ManualInputService();
    await input.start([]);
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(null),
        lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
        compositorWarningProvider.overrideWithValue(null),
        sectionsProvider.overrideWithValue(const []),
        powerPortProvider.overrideWithValue(_RecordingPower()..refuses = true),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(input.dispose);
    final shell = container.read(shellControllerProvider.notifier);

    container.read(modalProvider.notifier).show(const PowerMenuState());
    shell.navigate(NavKey.a);
    await pumpEventQueue();
    expect(container.read(toastProvider)?.severity, ToastSeverity.error);
    expect(container.read(toastProvider)?.message, contains('denied'));
  });

  group('PowerConfirmDialog', () {
    Future<void> pump(WidgetTester tester, PowerConfirmState? state) =>
        tester.pumpWidget(
          MaterialApp(
            home: ProviderScope(
              overrides: [
                settingsProvider.overrideWithValue(
                  const Settings(
                    statusBar: StatusBarSettings(showClock: false),
                  ),
                ),
                powerConfirmProvider.overrideWithValue(state),
              ],
              child: const LauncherScopeHost(child: PowerConfirmDialog()),
            ),
          ),
        );

    testWidgets('names the action and offers Cancel first', (tester) async {
      await pump(tester, const PowerConfirmState(PowerAction.powerOff));

      expect(find.text('Confirm: Power off'), findsOneWidget);
      // The row and the B hint both say Cancel.
      expect(find.text('Cancel'), findsNWidgets(2));
      expect(find.text('Yes, shut down'), findsOneWidget);
      expect(find.text('Restart'), findsNothing);
      expect(find.textContaining('will shut down'), findsOneWidget);
    });

    testWidgets('a restart says restart', (tester) async {
      await pump(
        tester,
        const PowerConfirmState(
          PowerAction.restart,
          selected: PowerConfirmChoice.confirm,
        ),
      );

      expect(find.text('Confirm: Restart'), findsOneWidget);
      expect(find.text('Yes, restart'), findsOneWidget);
      expect(find.textContaining('will restart'), findsOneWidget);
    });

    testWidgets('draws nothing while closed', (tester) async {
      await pump(tester, null);
      expect(find.text('Cancel'), findsNothing);
    });
  });
}
