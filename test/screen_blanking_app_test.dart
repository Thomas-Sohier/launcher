// Screen blanking seen from the app: host detection, gamescope argv, setting,
// lifecycle and the inputs that must be dropped.

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/input/navigation_input_region.dart';
import 'package:switch_launcher/src/app/input/wake_shield.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/idle/application/linux_screen_power.dart';
import 'package:switch_launcher/src/features/idle/application/screen_arbiter.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/settings/models/machine_capabilities.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

import 'support/screen_fakes.dart';

const _delay = Duration(minutes: 5);

class _Power implements PowerPort {
  final executed = <PowerAction>[];
  @override
  Future<void> execute(PowerAction action) async => executed.add(action);
}

class _Resume implements ResumeSource {
  bool closed = false;
  @override
  Stream<void> get resumed => const Stream.empty();
  @override
  Future<void> close() async => closed = true;
}

LifecycleSnapshot _snapshot(
  LifecycleState state, {
  GuideSessionState guide = GuideSessionState.closed,
  bool launching = false,
}) => state == LifecycleState.stopped && launching
    ? const PendingLaunch(applicationId: 'game', title: 'Game')
    : FollowedSession(
        state: state,
        applicationId: 'game',
        title: 'Game',
        guideState: guide,
        launching: launching,
      );

void main() {
  test('only the dedicated gamescope session blanks', () {
    const gamescope = {'GAMESCOPE_WAYLAND_DISPLAY': 'gamescope-0'};
    bool dedicated(Map<String, String> env) => isDedicatedGamescopeSession(env);
    expect(
      dedicated({...gamescope, 'XDG_CURRENT_DESKTOP': 'gamescope'}),
      isTrue,
    );
    expect(dedicated(gamescope), isTrue);
    expect(dedicated({...gamescope, 'XDG_CURRENT_DESKTOP': 'KDE'}), isFalse);
    expect(dedicated({...gamescope, 'SWAYSOCK': '/run/sway'}), isFalse);
    expect(dedicated({'XDG_CURRENT_DESKTOP': 'gamescope'}), isFalse);
  });

  group('LinuxScreenPower', () {
    final calls = <List<String>>[];
    var code = 0;
    Future<ProcessResult> run(String executable, List<String> arguments) async {
      calls.add([executable, ...arguments]);
      return ProcessResult(0, code, '', 'no gamescope');
    }

    setUp(() {
      calls.clear();
      code = 0;
    });

    test('switches both screens with a fixed argv', () async {
      final resume = _Resume();
      final port = LinuxScreenPower(runner: run, resume: resume);
      for (final on in [false, true]) {
        for (final panel in ScreenPanel.values) {
          await port.setOn(panel, on: on);
        }
      }
      expect(calls, [
        ['gamescopectl', 'drm_sleep_internal_screen', '1'],
        ['gamescopectl', 'drm_sleep_external_screen', '1'],
        ['gamescopectl', 'drm_sleep_internal_screen', '0'],
        ['gamescopectl', 'drm_sleep_external_screen', '0'],
      ]);
      await port.dispose();
      expect(resume.closed, isTrue);
    });

    test('a failure is typed, the other screen still asked', () async {
      code = 1;
      final port = LinuxScreenPower(runner: run, resume: _Resume());
      await expectLater(
        port.setOn(ScreenPanel.internal, on: true),
        throwsA(isA<ScreenPowerException>()),
      );
      final screens = ScreenArbiter(port);
      // Past the write of every screen made at creation.
      await pumpEventQueue();
      calls.clear();
      expect(await screens.setBlanked(blanked: true), isFalse);
      expect(calls, hasLength(2));
    });
  });

  group('setting', () {
    int read(Object? value) =>
        Settings.fromMap({'screen_off_minutes': value}).energy.screenOffMinutes;

    test('defaults to 2, keeps the offered values, snaps the others', () {
      expect(const Settings().energy.screenOffMinutes, 2);
      for (final minutes in EnergySettings.screenOffChoices) {
        expect(read(minutes), minutes);
        expect(
          Settings.fromMap(
            Settings(energy: EnergySettings(screenOffMinutes: minutes)).toMap(),
          ).energy.screenOffMinutes,
          minutes,
        );
      }
      expect(read(7), 5);
      expect(read(1), 2);
      expect(read(600), 30);
      expect(read(-3), 2);
      expect(read('never'), 2);
    });

    test('the row exists only where the launcher blanks', () {
      final power = kSettingsSchema.firstWhere(
        (c) => c.title == 'Power & display',
      );
      final row = power.rows.indexWhere((r) => r.label == 'Screen off');
      const settings = Settings();
      expect(power.selectableRowIndexesFor(settings), isNot(contains(row)));
      expect(
        power.selectableRowIndexesFor(
          settings,
          const MachineCapabilities(screenBlanking: true),
        ),
        contains(row),
      );
    });
  });

  group('lifecycle', () {
    void check(LifecycleSnapshot snapshot, {required bool blanks}) {
      fakeAsync((async) {
        final screen = FakeScreenPower();
        createScreenPowerPort = () => screen;
        addTearDown(() {
          createScreenPowerPort = () => const UnsupportedScreenPower();
        });
        final container = ProviderContainer(
          overrides: [
            settingsProvider.overrideWithValue(const Settings()),
            idleClockProvider.overrideWithValue(() => async.elapsed),
            lifecycleSnapshotProvider.overrideWith(
              (_) => Stream.value(snapshot),
            ),
          ],
        );
        // Listened as the app does: Riverpod pauses an unwatched provider.
        container.listen(screenBlankerProvider, (_, __) {});
        // Past the write of every screen made at creation.
        async.flushMicrotasks();
        screen.calls.clear();
        async.elapse(_delay + const Duration(seconds: 1));
        expect(screen.switches, blanks ? [false] : isEmpty);
        container.dispose();
        async.flushMicrotasks();
      });
    }

    test('an application on screen or starting keeps it on', () {
      check(_snapshot(LifecycleState.running), blanks: false);
      check(_snapshot(LifecycleState.stopped, launching: true), blanks: false);
      // Realtime stream: the menu leaves it running.
      check(
        _snapshot(LifecycleState.running, guide: GuideSessionState.open),
        blanks: false,
      );
    });

    test('the Guide menu over a frozen game blanks', () {
      check(
        _snapshot(LifecycleState.paused, guide: GuideSessionState.open),
        blanks: true,
      );
    });

    test('the home, with or without a retained session, blanks', () {
      check(_snapshot(LifecycleState.stopped), blanks: true);
      check(
        _snapshot(LifecycleState.paused, guide: GuideSessionState.retained),
        blanks: true,
      );
    });
  });

  test('in the shell, the waking press does nothing', () {
    fakeAsync((async) {
      final input = ManualInputService();
      final power = _Power();
      final screen = FakeScreenPower();
      createScreenPowerPort = () => screen;
      addTearDown(() {
        createScreenPowerPort = () => const UnsupportedScreenPower();
      });
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(null),
          compositorWarningProvider.overrideWithValue(null),
          settingsProvider.overrideWithValue(const Settings()),
          powerPortProvider.overrideWithValue(power),
          idleClockProvider.overrideWithValue(() => async.elapsed),
        ],
      );
      input.start([]);
      container.read(shellControllerProvider);
      async.flushMicrotasks();

      void tap(NavKey key) {
        input
          ..sendKey(key)
          ..sendKey(key, pressed: false);
        async.elapse(const Duration(seconds: 1));
      }

      for (final key in [NavKey.quickMenu, NavKey.power]) {
        async.elapse(_delay);
        tap(key);
        expect(screen.switches.last, isTrue);
        expect(container.read(modalProvider), isNull);
        expect(power.executed, isEmpty);
      }
      tap(NavKey.power);
      expect(power.executed, [PowerAction.sleep]);

      container.dispose();
      input.dispose();
      async.flushMicrotasks();
    });
  });

  group('widgets', () {
    ScreenBlanker blanker(WidgetTester tester, FakeScreenPower screen) {
      var now = Duration.zero;
      final b = ScreenBlanker(
        screens: ScreenArbiter(screen),
        readBrightness: () async => null,
        writeBrightness: (_) async {},
        monotonic: () => now,
        timer: (wait, tick) => Timer(wait, () {
          now += wait;
          tick();
        }),
      );
      addTearDown(() => now += const Duration(seconds: 1));
      return b..setDelay(_delay);
    }

    testWidgets('the tap waking an off screen reaches nothing', (tester) async {
      final screen = FakeScreenPower();
      final b = blanker(tester, screen);
      // Past the write of every screen made at creation.
      await tester.pump();
      screen.calls.clear();
      var taps = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: WakeShield(
            blanker: b,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump(_delay);
      await tester.pump();
      expect(screen.switches, [false]);

      await tester.tap(find.byType(GestureDetector), warnIfMissed: false);
      await tester.pump();
      expect(taps, 0);
      expect(screen.switches, [false, true]);
      await tester.pumpWidget(const SizedBox());
      unawaited(b.dispose());
      await tester.pump();
    });

    testWidgets('the key waking an off screen does not navigate', (
      tester,
    ) async {
      final screen = FakeScreenPower();
      final b = blanker(tester, screen);
      // Past the write of every screen made at creation.
      await tester.pump();
      screen.calls.clear();
      final navigated = <NavKey>[];
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: NavigationInputRegion(
            onNavigate: navigated.add,
            intercept: (key, event) {
              final id = key ?? event.physicalKey;
              return switch (event) {
                KeyDownEvent() => b.press(id),
                KeyUpEvent() => b.release(id),
                _ => b.repeat(id),
              };
            },
            child: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(_delay);
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(navigated, isEmpty);
      expect(screen.switches, [false, true]);
      await tester.pumpWidget(const SizedBox());
      unawaited(b.dispose());
      await tester.pump();
    });
  });
}
