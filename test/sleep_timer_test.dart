import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/sleep_timer_state.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';

class _RecordingPowerPort implements PowerPort {
  final executed = <PowerAction>[];
  bool shouldFail = false;

  @override
  Future<void> execute(PowerAction action) async {
    if (shouldFail) {
      throw PowerExecutionException(action, 'logind refused');
    }
    executed.add(action);
  }
}

void main() {
  test(
    'starts off, warns 1 minute before expiry, then suspends and resets',
    () {
      fakeAsync((async) {
        final start = DateTime(2026, 1, 1, 22);
        final power = _RecordingPowerPort();
        var warnings = 0;

        final container = ProviderContainer(
          overrides: [
            powerPortProvider.overrideWithValue(power),
            sleepTimerClockProvider.overrideWithValue(
              () => async.getClock(start).now(),
            ),
            sleepTimerWarningProvider.overrideWithValue(() => warnings++),
          ],
        );
        addTearDown(container.dispose);

        expect(container.read(sleepTimerProvider), const SleepTimerOff());

        container.read(sleepTimerProvider.notifier).setMinutes(15);
        final initial = container.read(sleepTimerProvider);
        expect(initial, isA<SleepTimerActive>());
        expect(
          (initial as SleepTimerActive).total,
          const Duration(minutes: 15),
        );
        expect(initial.remaining, const Duration(minutes: 15));

        // At 13 min elapsed (2 min left): no warning yet.
        async.elapse(const Duration(minutes: 13));
        expect(warnings, 0);
        expect(power.executed, isEmpty);
        expect(
          (container.read(sleepTimerProvider) as SleepTimerActive).remaining,
          const Duration(minutes: 2),
        );

        // At 14 min elapsed (1 min left): warning fires exactly once.
        async.elapse(const Duration(minutes: 1));
        expect(warnings, 1);
        expect(power.executed, isEmpty);

        // Advance 30 more seconds: warning does not repeat.
        async.elapse(const Duration(seconds: 30));
        expect(warnings, 1);
        expect(power.executed, isEmpty);

        // Advance final 30 seconds: suspends and resets to SleepTimerOff.
        async.elapse(const Duration(seconds: 30));
        expect(power.executed, [PowerAction.sleep]);
        expect(container.read(sleepTimerProvider), const SleepTimerOff());

        // Further time does not suspend again.
        async.elapse(const Duration(minutes: 5));
        expect(power.executed, [PowerAction.sleep]);
      });
    },
  );

  test('cancel stops the countdown without warning or suspending', () {
    fakeAsync((async) {
      final start = DateTime(2026, 1, 1, 22);
      final power = _RecordingPowerPort();
      var warnings = 0;

      final container = ProviderContainer(
        overrides: [
          powerPortProvider.overrideWithValue(power),
          sleepTimerClockProvider.overrideWithValue(
            () => async.getClock(start).now(),
          ),
          sleepTimerWarningProvider.overrideWithValue(() => warnings++),
        ],
      );
      addTearDown(container.dispose);

      container.read(sleepTimerProvider.notifier)
        ..setMinutes(30)
        ..cancel();

      expect(container.read(sleepTimerProvider), const SleepTimerOff());
      async.elapse(const Duration(minutes: 40));
      expect(warnings, 0);
      expect(power.executed, isEmpty);
    });
  });

  test('starting a new preset replaces the previous timer', () {
    fakeAsync((async) {
      final start = DateTime(2026, 1, 1, 22);
      final power = _RecordingPowerPort();
      var warnings = 0;

      final container = ProviderContainer(
        overrides: [
          powerPortProvider.overrideWithValue(power),
          sleepTimerClockProvider.overrideWithValue(
            () => async.getClock(start).now(),
          ),
          sleepTimerWarningProvider.overrideWithValue(() => warnings++),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(sleepTimerProvider.notifier)
        ..setMinutes(15);
      async.elapse(const Duration(minutes: 10));

      notifier.setMinutes(45);
      async.elapse(const Duration(minutes: 10));
      expect(warnings, 0);
      expect(power.executed, isEmpty);

      async.elapse(const Duration(minutes: 34));
      expect(warnings, 1);
      expect(power.executed, isEmpty);

      async.elapse(const Duration(minutes: 1));
      expect(power.executed, [PowerAction.sleep]);
    });
  });

  test('dispose cancels the active timer cleanly', () {
    fakeAsync((async) {
      final start = DateTime(2026, 1, 1, 22);
      final power = _RecordingPowerPort();
      var warnings = 0;

      final container = ProviderContainer(
        overrides: [
          powerPortProvider.overrideWithValue(power),
          sleepTimerClockProvider.overrideWithValue(
            () => async.getClock(start).now(),
          ),
          sleepTimerWarningProvider.overrideWithValue(() => warnings++),
        ],
      );

      container.read(sleepTimerProvider.notifier).setMinutes(15);
      container.dispose();

      async.elapse(const Duration(minutes: 20));
      expect(warnings, 0);
      expect(power.executed, isEmpty);
    });
  });

  test('setMinutes(0) cancels and resets to SleepTimerOff', () {
    fakeAsync((async) {
      final start = DateTime(2026, 1, 1, 22);
      final power = _RecordingPowerPort();
      final container = ProviderContainer(
        overrides: [
          powerPortProvider.overrideWithValue(power),
          sleepTimerClockProvider.overrideWithValue(
            () => async.getClock(start).now(),
          ),
          sleepTimerWarningProvider.overrideWithValue(() {}),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(sleepTimerProvider.notifier)
        ..setMinutes(60);
      expect(container.read(sleepTimerProvider), isA<SleepTimerActive>());

      notifier.setMinutes(0);
      expect(container.read(sleepTimerProvider), const SleepTimerOff());
      async.elapse(const Duration(minutes: 70));
      expect(power.executed, isEmpty);
    });
  });
}
