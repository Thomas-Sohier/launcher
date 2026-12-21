// The power button: short press sleeps, long press opens the Power menu, and
// the press that wakes the machine does not put it back to sleep.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/power_button.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';

class _RecordingPower implements PowerPort {
  final executed = <PowerAction>[];
  @override
  Future<void> execute(PowerAction action) async => executed.add(action);
}

void main() {
  late List<String> fired;
  // Monotonic clock driven by the test: it does not advance while the
  // machine sleeps, which is what the holdoff relies on.
  var now = Duration.zero;

  PowerButton make() => PowerButton(
    onShortPress: () => fired.add('sleep'),
    onLongPress: () => fired.add('menu'),
    monotonic: () => now,
    longPress: const Duration(milliseconds: 800),
    holdoff: const Duration(seconds: 5),
  );

  const down = NavEvent(NavKey.power, true);
  const up = NavEvent(NavKey.power, false);
  const ms = Duration(milliseconds: 1);

  setUp(() {
    fired = [];
    now = Duration.zero;
  });

  test('a short press sleeps on release', () {
    fakeAsync((async) {
      final b = make()..handle(down);
      async.elapse(ms * 200);
      expect(fired, isEmpty);
      b.handle(up);
      expect(fired, ['sleep']);
      b.dispose();
    });
  });

  test('a long press opens the menu once, its release does nothing', () {
    fakeAsync((async) {
      final b = make()..handle(down);
      async.elapse(ms * 799);
      expect(fired, isEmpty);
      async.elapse(ms * 1);
      expect(fired, ['menu']);
      async.elapse(const Duration(seconds: 2));
      b.handle(up);
      expect(fired, ['menu']);
      b.dispose();
    });
  });

  test('the press that wakes the machine does not sleep it again', () {
    fakeAsync((async) {
      final b = make()
        ..handle(down)
        ..handle(up);
      expect(fired, ['sleep']);
      // Asleep for hours: the monotonic clock barely moved when the wake-up
      // press arrives.
      now += const Duration(milliseconds: 600);
      b
        ..handle(down)
        ..handle(up);
      expect(fired, ['sleep']);
      // Once the holdoff is over, the button works again.
      now += const Duration(seconds: 5);
      b
        ..handle(down)
        ..handle(up);
      expect(fired, ['sleep', 'sleep']);
      b.dispose();
    });
  });

  test('other keys and a stray release are ignored', () {
    fakeAsync((async) {
      final b = make()
        ..handle(const NavEvent(NavKey.a, true))
        ..handle(const NavEvent(NavKey.a, false))
        ..handle(up);
      async.elapse(const Duration(seconds: 1));
      expect(fired, isEmpty);
      b.dispose();
    });
  });

  group('shell', () {
    test('a short press of the power button puts the machine to sleep, a '
        'long one opens the Power menu', () {
      fakeAsync((async) {
        final input = ManualInputService();
        final power = _RecordingPower();
        final container = ProviderContainer(
          overrides: [
            inputServiceProvider.overrideWithValue(input),
            appControllerProvider.overrideWithValue(null),
            compositorWarningProvider.overrideWithValue(null),
            powerPortProvider.overrideWithValue(power),
          ],
        );
        input.start([]);
        container.read(shellControllerProvider);
        async.flushMicrotasks();

        // Long press: the Power menu, nothing runs.
        input.sendKey(NavKey.power);
        async.elapse(const Duration(seconds: 1));
        expect(container.read(powerMenuProvider), PowerAction.sleep);
        input.sendKey(NavKey.power, pressed: false);
        async.flushMicrotasks();
        expect(power.executed, isEmpty);

        // Short press: sleep.
        input
          ..sendKey(NavKey.power)
          ..sendKey(NavKey.power, pressed: false);
        async.flushMicrotasks();
        expect(power.executed, [PowerAction.sleep]);

        container.dispose();
        input.dispose();
        async.flushMicrotasks();
      });
    });
  });
}
