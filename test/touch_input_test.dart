// Touch screen: a first tap selects, a tap on the selection is A, drawn
// buttons are their key, a swipe walks the D-pad.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';

class _RecordingPower implements PowerPort {
  final executed = <PowerAction>[];

  @override
  Future<void> execute(PowerAction action) async => executed.add(action);
}

Future<ProviderContainer> _shell() async {
  final input = ManualInputService();
  await input.start([]);
  final container = ProviderContainer(
    overrides: [
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(null),
      lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
      compositorWarningProvider.overrideWithValue(null),
      settingsProvider.overrideWithValue(const Settings(showClock: false)),
      assetsRootProvider.overrideWithValue('/unused'),
      sectionsProvider.overrideWithValue(const []),
      powerPortProvider.overrideWithValue(_RecordingPower()),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(input.dispose);
  container.read(shellControllerProvider.notifier);
  return container;
}

void main() {
  group('ShellController.touch', () {
    test('a first tap selects a row, a second one activates it', () async {
      final container = await _shell();
      final shell = container.read(shellControllerProvider.notifier);
      container
          .read(modalProvider.notifier)
          .show(const PowerMenuState(PowerAction.sleep));

      shell.touch(const TouchItem(TouchArea.choice, PowerAction.powerOff));
      expect(
        container.read(modalProvider),
        const PowerMenuState(PowerAction.powerOff),
      );

      shell.touch(const TouchItem(TouchArea.choice, PowerAction.powerOff));
      expect(
        container.read(powerConfirmProvider)?.action,
        PowerAction.powerOff,
      );
    });

    test('a drawn B closes the modal', () async {
      final container = await _shell();
      container
          .read(modalProvider.notifier)
          .show(const PowerMenuState(PowerAction.sleep));

      container
          .read(shellControllerProvider.notifier)
          .touch(const TouchKey(NavKey.b));

      expect(container.read(modalProvider), isNull);
    });

    test('a value of another surface is ignored', () async {
      final container = await _shell();
      const menu = PowerMenuState(PowerAction.sleep);
      container.read(modalProvider.notifier).show(menu);

      container
          .read(shellControllerProvider.notifier)
          .touch(const TouchItem(TouchArea.tile, 3));

      expect(container.read(modalProvider), menu);
    });
  });

  group('settings selection', () {
    test('a row takes the cursor only if it can hold it', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final nav = container.read(settingsNavProvider.notifier);
      final category = kSettingsSchema.first;
      final selectable = category.selectableRowIndexes;

      expect(nav.selectRow(selectable.last), isTrue);
      expect(container.read(settingsNavProvider).onContent, isTrue);
      expect(nav.selectRow(selectable.last), isFalse);
      final heading = category.rows.indexWhere((r) => r.isSectionHeading);
      if (heading >= 0) expect(nav.selectRow(heading), isFalse);

      expect(nav.selectCategory(2), isTrue);
      final state = container.read(settingsNavProvider);
      expect(state.categoryIndex, 2);
      expect(state.onContent, isFalse);
    });
  });

  group('widgets', () {
    testWidgets('Touchable reports its target, and is inert without input', (
      tester,
    ) async {
      final touched = <TouchTarget>[];
      await tester.pumpWidget(
        TouchInput(
          onTouch: touched.add,
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: Touchable(
              target: TouchKey(NavKey.b),
              child: SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(SizedBox));
      expect(touched, [const TouchKey(NavKey.b)]);

      await tester.pumpWidget(
        const Touchable(
          target: TouchKey(NavKey.b),
          child: SizedBox(width: 100, height: 100),
        ),
      );
      expect(find.byType(GestureDetector), findsNothing);
    });

    testWidgets('a swipe left walks right, one step per item', (tester) async {
      final touched = <TouchTarget>[];
      await tester.pumpWidget(
        TouchInput(
          onTouch: touched.add,
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: SwipeToNavigate(
              axis: Axis.horizontal,
              step: 100,
              child: SizedBox(width: 800, height: 200),
            ),
          ),
        ),
      );
      await tester.drag(find.byType(SizedBox), const Offset(-250, 0));
      expect(touched, const [TouchKey(NavKey.right), TouchKey(NavKey.right)]);
    });
  });
}
