import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/idle/application/screen_arbiter.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';

import 'support/screen_fakes.dart';

const _delay = Duration(minutes: 5);
const _dimAt = Duration(minutes: 4, seconds: 30);
const _sec = Duration(seconds: 1);

class _Rig {
  _Rig(this.async, {bool supported = true})
    : screen = FakeScreenPower(supported: supported) {
    screens = ScreenArbiter(screen);
    blanker = ScreenBlanker(
      screens: screens,
      readBrightness: () async => brightness,
      writeBrightness: (value) async {
        if (writeFails) throw StateError('no logind');
        writes.add(value);
        brightness = value;
      },
      monotonic: () => async.elapsed,
      timer: (wait, tick) {
        timers++;
        return Timer(wait, tick);
      },
    )..setDelay(_delay);
    // Past the write of every screen made at creation.
    async.flushMicrotasks();
    screen.calls.clear();
  }

  final FakeAsync async;
  final FakeScreenPower screen;
  late final ScreenArbiter screens;
  late final ScreenBlanker blanker;
  double? brightness = 0.8;
  bool writeFails = false;
  final writes = <double>[];
  int timers = 0;

  List<bool> get switches => screen.switches;

  void wait(Duration duration) => async.elapse(duration);
}

void _run(void Function(_Rig rig) body, {bool supported = true}) =>
    fakeAsync((async) => body(_Rig(async, supported: supported)));

void main() {
  test('dims 30 s before the delay, then switches off', () {
    _run((rig) {
      rig.wait(_dimAt - _sec);
      expect(rig.writes, isEmpty);
      rig.wait(_sec);
      expect(rig.brightness, closeTo(0.24, 1e-9));
      expect(rig.switches, isEmpty);
      rig.wait(const Duration(seconds: 30));
      expect(rig.switches, [false]);
      expect(rig.blanker.swallowing, isTrue);
      // Nothing left to do while off.
      expect(rig.async.pendingTimers, isEmpty);
    });
  });

  test('activity pushes the deadline without a timer per event', () {
    _run((rig) {
      for (var i = 0; i < 1000; i++) {
        rig.wait(const Duration(milliseconds: 10));
        rig.blanker.activity();
      }
      expect(rig.timers, 1);
      rig.wait(_dimAt - _sec);
      expect(rig.writes, isEmpty);
      rig.wait(_sec);
      expect(rig.writes, hasLength(1));
    });
  });

  test('a press while dimmed restores the brightness and acts', () {
    _run((rig) {
      rig.wait(_dimAt);
      expect(rig.blanker.press(NavKey.a), isFalse);
      rig.wait(_sec);
      expect(rig.brightness, 0.8);
      expect(rig.switches, isEmpty);
    });
  });

  test('the press waking an off screen is dropped, release included', () {
    _run((rig) {
      rig.wait(_delay);
      expect(rig.blanker.press(NavKey.a), isTrue);
      expect(rig.blanker.repeat(NavKey.a), isTrue);
      rig.wait(_sec);
      expect(rig.switches, [false, true]);
      expect(rig.brightness, 0.8);
      expect(rig.blanker.repeat(NavKey.a), isTrue);
      expect(rig.blanker.release(NavKey.a), isTrue);
      expect(rig.blanker.press(NavKey.a), isFalse);
      expect(rig.blanker.release(NavKey.a), isFalse);
    });
  });

  test('a press following the activity event that woke is dropped too', () {
    _run((rig) {
      rig.wait(_delay);
      rig.blanker.activity();
      rig.wait(const Duration(milliseconds: 5));
      expect(rig.blanker.press(NavKey.volumeUp), isTrue);
    });
  });

  test('a brightness changed while dimmed is not overwritten', () {
    _run((rig) {
      rig.wait(_dimAt);
      rig.brightness = 0.6;
      rig.blanker.activity();
      rig.wait(_sec);
      expect(rig.brightness, 0.6);
      expect(rig.writes, hasLength(1));
    });
  });

  test('without a backlight the screen still goes off', () {
    _run((rig) {
      rig.brightness = null;
      rig.wait(_delay);
      expect(rig.writes, isEmpty);
      expect(rig.switches, [false]);
    });
  });

  test('a brightness that cannot be written does not stop the switch', () {
    _run((rig) {
      rig.writeFails = true;
      rig.wait(_delay);
      expect(rig.switches, [false]);
    });
  });

  test('a failed switch-off restores and does not retry in a loop', () {
    _run((rig) {
      rig.screen.failOff = true;
      rig.wait(_delay);
      expect(rig.switches, [false, true]);
      expect(rig.brightness, 0.8);
      expect(rig.blanker.swallowing, isFalse);
      rig.wait(const Duration(hours: 1));
      expect(rig.switches, [false, true]);
      // One try per idle period.
      rig.blanker.activity();
      rig.wait(_delay);
      expect(rig.switches, [false, true, false, true]);
    });
  });

  test('a failed switch-on is tried again at the next activity', () {
    _run((rig) {
      rig.wait(_delay);
      rig.screen.failOn = true;
      rig.blanker.activity();
      rig.wait(_sec);
      rig.screen.failOn = false;
      rig.blanker.activity();
      rig.wait(_sec);
      expect(rig.switches, [false, true, true]);
      rig.blanker.activity();
      rig.wait(_sec);
      expect(rig.switches, hasLength(3));
    });
  });

  test('nothing happens away from the home; the delay restarts there', () {
    _run((rig) {
      rig.blanker.setAtHome(atHome: false);
      rig.wait(const Duration(hours: 1));
      expect(rig.writes, isEmpty);
      expect(rig.switches, isEmpty);
      rig.blanker.setAtHome(atHome: true);
      rig.wait(_dimAt - _sec);
      expect(rig.writes, isEmpty);
      rig.wait(const Duration(seconds: 31));
      expect(rig.switches, [false]);
    });
  });

  test('leaving the home while off switches the screen back on', () {
    _run((rig) {
      rig.wait(_delay);
      rig.blanker.setAtHome(atHome: false);
      rig.wait(_sec);
      expect(rig.switches, [false, true]);
      expect(rig.brightness, 0.8);
    });
  });

  test('the delay changes live; never disables', () {
    _run((rig) {
      rig.wait(const Duration(minutes: 4));
      rig.blanker.setDelay(const Duration(minutes: 2));
      rig.wait(const Duration(minutes: 1, seconds: 29));
      expect(rig.writes, isEmpty);
      rig.wait(_sec);
      expect(rig.writes, hasLength(1));
      rig.blanker.setDelay(null);
      rig.wait(const Duration(hours: 1));
      expect(rig.brightness, 0.8);
      expect(rig.switches, isEmpty);
    });
  });

  test('resuming from sleep switches on; the power press is dropped', () {
    _run((rig) {
      rig.wait(_delay);
      rig.screen.resume();
      rig.wait(const Duration(seconds: 1));
      expect(rig.switches, [false, true]);
      expect(rig.brightness, 0.8);
      expect(rig.blanker.press(NavKey.power), isTrue);
      rig.wait(ScreenBlanker.resumeGuard);
      expect(rig.blanker.press(NavKey.power), isFalse);
    });
  });

  for (final (name, idle) in [('dimmed', _dimAt), ('off', _delay)]) {
    test('dispose while $name leaves the screen on and bright', () {
      _run((rig) {
        rig.wait(idle);
        var done = false;
        unawaited(rig.blanker.dispose().then((_) => done = true));
        unawaited(rig.blanker.dispose());
        rig.async.flushMicrotasks();
        expect(done, isTrue);
        expect(rig.brightness, 0.8);
        expect(rig.switches.where((on) => !on).length, idle == _delay ? 1 : 0);
        expect(rig.switches.lastOrNull, idle == _delay ? true : null);
        unawaited(rig.screens.close());
        rig.async.flushMicrotasks();
        expect(rig.screen.disposed, isTrue);
        rig.blanker.activity();
        expect(rig.async.pendingTimers, isEmpty);
      });
    });
  }

  test('an unsupported host is left alone', () {
    _run((rig) {
      rig.wait(const Duration(hours: 1));
      expect(rig.timers, 0);
      expect(rig.writes, isEmpty);
      expect(rig.blanker.press(NavKey.a), isFalse);
    }, supported: false);
  });
}
