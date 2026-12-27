import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/idle/application/screen_arbiter.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';

class _FakeScreenPower implements ScreenPowerPort {
  final _resume = StreamController<void>.broadcast();
  final calls = <bool>[];

  @override
  bool get isSupported => true;

  @override
  Stream<void> get onResume => _resume.stream;

  @override
  Future<void> setOn(ScreenPanel panel, {required bool on}) async {
    // The external screen follows idle blanking alone.
    if (panel == ScreenPanel.external) calls.add(on);
  }

  @override
  Future<void> dispose() => _resume.close();
}

void main() {
  test('auto-sleep fires after screen-off delay when on battery', () {
    fakeAsync((async) {
      var sleepCalls = 0;
      const onBattery = true;
      final screen = _FakeScreenPower();
      final blanker = ScreenBlanker(
        screens: ScreenArbiter(screen),
        readBrightness: () async => 0.8,
        writeBrightness: (_) async {},
        onSleep: () async => sleepCalls++,
        isOnBattery: () => onBattery,
        monotonic: () => async.elapsed,
        timer: Timer.new,
      );
      blanker.setDelay(const Duration(minutes: 2));
      blanker.setSleepDelay(const Duration(minutes: 15));
      // Past the write of every screen made at creation.
      async.flushMicrotasks();
      screen.calls.clear();

      async.elapse(const Duration(minutes: 2));
      expect(screen.calls, [false]);
      expect(sleepCalls, 0);

      async.elapse(const Duration(minutes: 14, seconds: 59));
      expect(sleepCalls, 0);

      async.elapse(const Duration(seconds: 1));
      expect(sleepCalls, 1);

      async.elapse(const Duration(minutes: 30));
      expect(sleepCalls, 1);

      unawaited(blanker.dispose());
      async.flushMicrotasks();
    });
  });

  test('auto-sleep does not fire while plugged in', () {
    fakeAsync((async) {
      var sleepCalls = 0;
      final screen = _FakeScreenPower();
      final blanker = ScreenBlanker(
        screens: ScreenArbiter(screen),
        readBrightness: () async => 0.8,
        writeBrightness: (_) async {},
        onSleep: () async => sleepCalls++,
        isOnBattery: () => false,
        monotonic: () => async.elapsed,
        timer: Timer.new,
      );
      blanker.setDelay(const Duration(minutes: 2));
      blanker.setSleepDelay(const Duration(minutes: 15));
      // Past the write of every screen made at creation.
      async.flushMicrotasks();
      screen.calls.clear();

      async.elapse(const Duration(minutes: 20));
      expect(screen.calls, [false]);
      expect(sleepCalls, 0);

      unawaited(blanker.dispose());
      async.flushMicrotasks();
    });
  });

  test('activity before sleep deadline cancels auto-sleep', () {
    fakeAsync((async) {
      var sleepCalls = 0;
      final screen = _FakeScreenPower();
      final blanker = ScreenBlanker(
        screens: ScreenArbiter(screen),
        readBrightness: () async => 0.8,
        writeBrightness: (_) async {},
        onSleep: () async => sleepCalls++,
        isOnBattery: () => true,
        monotonic: () => async.elapsed,
        timer: Timer.new,
      );
      blanker.setDelay(const Duration(minutes: 2));
      blanker.setSleepDelay(const Duration(minutes: 15));
      // Past the write of every screen made at creation.
      async.flushMicrotasks();
      screen.calls.clear();

      async.elapse(const Duration(minutes: 10));
      expect(screen.calls, [false]);
      blanker.activity();
      async.elapse(const Duration(minutes: 10));
      expect(sleepCalls, 0);

      unawaited(blanker.dispose());
      async.flushMicrotasks();
    });
  });

  test('unplugging with the screen off starts the sleep delay', () {
    fakeAsync((async) {
      var sleepCalls = 0;
      var onBattery = false;
      final blanker =
          ScreenBlanker(
              screens: ScreenArbiter(_FakeScreenPower()),
              readBrightness: () async => 0.8,
              writeBrightness: (_) async {},
              onSleep: () async => sleepCalls++,
              isOnBattery: () => onBattery,
              monotonic: () => async.elapsed,
              timer: Timer.new,
            )
            ..setDelay(const Duration(minutes: 2))
            ..setSleepDelay(const Duration(minutes: 15));

      async.elapse(const Duration(hours: 10));
      expect(sleepCalls, 0);
      onBattery = true;
      blanker.unplugged();
      async.elapse(const Duration(minutes: 14));
      expect(sleepCalls, 0);
      async.elapse(const Duration(minutes: 1));
      expect(sleepCalls, 1);

      // Asked once per time off.
      blanker.unplugged();
      async.elapse(const Duration(hours: 1));
      expect(sleepCalls, 1);

      // Awake: nothing to start over.
      blanker
        ..activity()
        ..unplugged();
      async.elapse(const Duration(minutes: 1));
      expect(sleepCalls, 1);

      unawaited(blanker.dispose());
      async.flushMicrotasks();
    });
  });
}
