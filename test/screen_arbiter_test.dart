// Idle blanking and Smart Dock switching the same screens: what ends up lit,
// whatever the order, the failures and the shutdown.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/dock/application/external_display_port.dart';
import 'package:switch_launcher/src/features/idle/application/screen_arbiter.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/dock_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/termination_providers.dart';

import 'support/screen_fakes.dart';

const _delay = Duration(minutes: 5);
const _sec = Duration(seconds: 1);

const _internalOn = (ScreenPanel.internal, true);
const _internalOff = (ScreenPanel.internal, false);
const _externalOn = (ScreenPanel.external, true);
const _externalOff = (ScreenPanel.external, false);

class _Plugged implements ExternalDisplayPort {
  @override
  Stream<bool> watchExternalConnected() => Stream.value(true);
}

class _Rig {
  _Rig(this.async) {
    screens = ScreenArbiter(screen);
    blanker = ScreenBlanker(
      screens: screens,
      readBrightness: () async => 0.8,
      writeBrightness: (_) => brightness?.future ?? Future<void>.value(),
      monotonic: () => async.elapsed,
      timer: Timer.new,
    )..setDelay(_delay);
    // Past the write of every screen made at creation.
    async.flushMicrotasks();
    screen.calls.clear();
  }

  final FakeAsync async;
  final screen = FakeScreenPower();
  late final ScreenArbiter screens;
  late final ScreenBlanker blanker;

  /// Holds brightness writes back.
  Completer<void>? brightness;

  void wait([Duration duration = _sec]) => async.elapse(duration);

  void idle() => wait(_delay);

  void wake() {
    blanker.press(NavKey.a);
    wait();
  }

  void dock({required bool docked}) {
    unawaited(screens.setInternalCut(cut: docked));
    wait();
  }

  /// The writes since the last call.
  List<(ScreenPanel, bool)> written() {
    final calls = [...screen.calls];
    screen.calls.clear();
    return calls;
  }
}

void _run(void Function(_Rig rig) body) =>
    fakeAsync((async) => body(_Rig(async)));

void main() {
  // A killed launcher leaves whatever it had switched off.
  test('a new arbiter switches on every screen', () {
    fakeAsync((async) {
      final screen = FakeScreenPower();
      ScreenArbiter(screen);
      async.flushMicrotasks();
      expect(screen.calls, [_internalOn, _externalOn]);
    });
  });

  test('docked from the start, only the external screen is lit', () {
    fakeAsync((async) {
      final screen = FakeScreenPower();
      unawaited(ScreenArbiter(screen).setInternalCut(cut: true));
      async.flushMicrotasks();
      expect(screen.calls, [_internalOff, _externalOn]);
    });
  });

  test('docked, blanking and waking leave the internal screen off', () {
    _run((rig) {
      rig.dock(docked: true);
      expect(rig.written(), [_internalOff]);
      rig.idle();
      expect(rig.written(), [_externalOff]);
      rig.wake();
      expect(rig.written(), [_externalOn]);
      rig.dock(docked: false);
      expect(rig.written(), [_internalOn]);
    });
  });

  test('docking and undocking while blanked light nothing until the wake', () {
    _run((rig) {
      rig.idle();
      expect(rig.written(), [_internalOff, _externalOff]);
      rig.dock(docked: true);
      rig.dock(docked: false);
      expect(rig.written(), isEmpty);
      rig.wake();
      expect(rig.written(), [_internalOn, _externalOn]);
    });
  });

  test('back from sleep while docked, the internal screen stays off', () {
    _run((rig) {
      rig.dock(docked: true);
      for (final blanked in [false, true]) {
        if (blanked) rig.idle();
        rig.written();
        rig.screen.resume();
        rig.wait();
        expect(rig.written(), [_internalOff, _externalOn]);
      }
    });
  });

  test('a failed switch-on after blanking is tried again on activity', () {
    _run((rig) {
      rig.idle();
      rig.written();
      rig.screen.failOn = true;
      rig.wake();
      expect(rig.written(), [_internalOn, _externalOn]);
      rig.screen.failOn = false;
      rig.wake();
      expect(rig.written(), [_internalOn, _externalOn]);
      rig.wake();
      expect(rig.written(), isEmpty);
    });
  });

  test('a failed switch-on after undocking is tried again on activity', () {
    _run((rig) {
      rig.dock(docked: true);
      rig.screen.failOn = true;
      rig.dock(docked: false);
      rig.written();
      rig.screen.failOn = false;
      rig.wake();
      expect(rig.written(), [_internalOn]);
    });
  });

  test('a failed dock switch-off does not keep blanking off that screen', () {
    _run((rig) {
      rig.screen.failOff = true;
      rig.dock(docked: true);
      rig.screen.failOff = false;
      rig.written();
      rig.idle();
      expect(rig.written(), [_internalOff, _externalOff]);
    });
  });

  test('a failed blanking while docked relights the external screen only', () {
    _run((rig) {
      rig.dock(docked: true);
      rig.written();
      rig.screen.failOff = true;
      rig.idle();
      expect(rig.written(), [_externalOff, _externalOn]);
      expect(rig.blanker.swallowing, isFalse);
    });
  });

  test('closing during a write leaves both screens on, for good', () {
    _run((rig) {
      rig.dock(docked: true);
      rig.written();
      final hold = rig.screen.hold = Completer<void>();
      rig.idle();
      unawaited(rig.screens.close());
      unawaited(rig.screens.setInternalCut(cut: true));
      unawaited(rig.screens.setBlanked(blanked: true));
      hold.complete();
      rig.wait();
      expect(rig.written(), [_externalOff, _internalOn, _externalOn]);
      expect(rig.screen.disposed, isTrue);
    });
  });

  test('the app providers: wake while docked, then shutdown', () {
    fakeAsync((async) {
      final screen = FakeScreenPower();
      createScreenPowerPort = () => screen;
      addTearDown(() {
        createScreenPowerPort = () => const UnsupportedScreenPower();
      });
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWithValue(
            const Settings(energy: EnergySettings(smartDock: true)),
          ),
          externalDisplayPortProvider.overrideWithValue(_Plugged()),
          idleClockProvider.overrideWithValue(() => async.elapsed),
          lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
        ],
      );
      container
        ..listen(screenBlankerProvider, (_, __) {})
        ..listen(dockSyncProvider, (_, __) {});
      async.elapse(_delay);
      container.read(screenBlankerProvider).press(NavKey.a);
      async.elapse(_sec);
      expect(
        screen.calls.where((c) => c.$1 == ScreenPanel.internal).last,
        _internalOff,
      );
      expect(screen.switches.last, isTrue);

      unawaited(
        releaseScreens(
          container.read(screenBlankerProvider),
          container.read(screenArbiterProvider),
        ),
      );
      async.flushMicrotasks();
      expect(screen.calls.last, _internalOn);
      container.dispose();
      async.flushMicrotasks();
    });
  });

  for (final blanked in [false, true]) {
    test('shutdown while docked${blanked ? ' and blanked' : ''}', () {
      _run((rig) {
        rig.dock(docked: true);
        if (blanked) rig.idle();
        rig.written();
        var done = false;
        unawaited(
          releaseScreens(rig.blanker, rig.screens).then((_) => done = true),
        );
        rig.async.flushMicrotasks();
        expect(done, isTrue);
        expect(rig.written(), [_internalOn, if (blanked) _externalOn]);
        expect(rig.screen.disposed, isTrue);
      });
    });
  }

  test('shutdown lights the screens without waiting for the brightness', () {
    _run((rig) {
      rig.dock(docked: true);
      rig.idle();
      rig.written();
      rig.brightness = Completer<void>();
      var done = false;
      unawaited(
        releaseScreens(rig.blanker, rig.screens).then((_) => done = true),
      );
      rig.async.flushMicrotasks();
      expect(rig.written(), [_internalOn, _externalOn]);
      expect(done, isFalse);
      rig.wait(const Duration(seconds: 2));
      expect(done, isTrue);
    });
  });
}
