// The power button: a press sleeps, and the press that wakes the machine does
// not put it back to sleep.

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
    onPress: () => fired.add('sleep'),
    monotonic: () => now,
    holdoff: const Duration(seconds: 5),
  );

  const down = NavEvent(NavKey.power, true);
  const up = NavEvent(NavKey.power, false);

  setUp(() {
    fired = [];
    now = Duration.zero;
  });

  test('a press sleeps at once, its release does nothing', () {
    final b = make()..handle(down);
    expect(fired, ['sleep']);
    b.handle(up);
    expect(fired, ['sleep']);
  });

  test('the press that wakes the machine does not sleep it again', () {
    final b = make()
      ..handle(down)
      ..handle(up);
    // Asleep for hours: the monotonic clock barely moved when the wake-up
    // press arrives.
    now += const Duration(milliseconds: 600);
    b
      ..handle(down)
      ..handle(up);
    expect(fired, ['sleep']);
    // Once the holdoff is over, the button works again.
    now += const Duration(seconds: 5);
    b.handle(down);
    expect(fired, ['sleep', 'sleep']);
  });

  test('other keys are ignored', () {
    make()
      ..handle(const NavEvent(NavKey.a, true))
      ..handle(const NavEvent(NavKey.a, false));
    expect(fired, isEmpty);
  });

  test('in the shell, the power button puts the machine to sleep', () {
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

      input
        ..sendKey(NavKey.power)
        ..sendKey(NavKey.power, pressed: false);
      async.flushMicrotasks();
      expect(power.executed, [PowerAction.sleep]);
      expect(container.read(powerMenuProvider), isNull);

      container.dispose();
      input.dispose();
      async.flushMicrotasks();
    });
  });
}
