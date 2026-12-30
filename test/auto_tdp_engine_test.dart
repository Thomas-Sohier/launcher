import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/energy/models/auto_tdp_engine.dart';
import 'package:switch_launcher/src/features/energy/models/auto_tdp_state.dart';

void main() {
  group('AutoTdpConfig', () {
    test('has smooth-first default values', () {
      const config = AutoTdpConfig();

      expect(config.defaultMinWatts, 8);
      expect(config.defaultTargetFps, 60);
      expect(config.rampUpThreshold, 0.96);
      expect(config.hardDropThreshold, 0.90);
      expect(config.rampUpSamples, 2);
      expect(config.rampDownThreshold, 0.99);
      expect(config.rampDownSamples, 4);
      expect(config.rampDownStep, 1);
      expect(config.rampUpStep, 2);
      expect(config.hardDropStep, 3);
      expect(config.settleAfterChange, const Duration(seconds: 3));
      expect(config.cooldownAfterRaise, const Duration(seconds: 8));
    });

    test('value equality and hashCode', () {
      const a = AutoTdpConfig();
      const b = AutoTdpConfig();
      const c = AutoTdpConfig(rampDownStep: 2);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });

  group('AutoTdpEngine', () {
    AutoTdpEngine createEngine({
      int minWatts = 8,
      int maxWatts = 25,
      int targetFps = 60,
      int initialWatts = 15,
      AutoTdpConfig config = const AutoTdpConfig(),
    }) {
      return AutoTdpEngine(
        minWatts: minWatts,
        maxWatts: maxWatts,
        targetFps: targetFps,
        initialWatts: initialWatts,
        config: config,
      );
    }

    test('ignores invalid FPS samples (<= 0, NaN, infinite)', () {
      final engine = createEngine();

      expect(engine.feed(0, now: const Duration(seconds: 1)), isNull);
      expect(engine.feed(-10, now: const Duration(seconds: 2)), isNull);
      expect(engine.feed(double.nan, now: const Duration(seconds: 3)), isNull);
      expect(
        engine.feed(double.infinity, now: const Duration(seconds: 4)),
        isNull,
      );
      expect(
        engine.feed(double.negativeInfinity, now: const Duration(seconds: 5)),
        isNull,
      );
    });

    test(
      'smooth-first ramp-up on mild drop (92% FPS -> +2 W after 2 samples)',
      () {
        final engine = createEngine();
        // 92% of 60 FPS = 55.2 FPS (between 90% and 96%).
        const mildFps = 55.2;

        expect(engine.feed(mildFps, now: const Duration(seconds: 1)), isNull);
        expect(engine.feed(mildFps, now: const Duration(seconds: 2)), 17);
      },
    );

    test('urgent ramp-up on hard drop (80% FPS -> +3 W after 2 samples)', () {
      final engine = createEngine();
      // 80% of 60 FPS = 48.0 FPS (< 90%).
      const hardFps = 48.0;

      expect(engine.feed(hardFps, now: const Duration(seconds: 1)), isNull);
      expect(engine.feed(hardFps, now: const Duration(seconds: 2)), 18);
    });

    test('deadband (97% FPS) holds steady and resets counters', () {
      final engine = createEngine();
      // 97% of 60 FPS = 58.2 FPS (between 96% and 99%).
      const deadbandFps = 58.2;

      // Feed 1 drop sample, then deadband should reset the drop counter.
      expect(engine.feed(55.0, now: const Duration(seconds: 1)), isNull);
      expect(engine.feed(deadbandFps, now: const Duration(seconds: 2)), isNull);
      // Next single drop sample should not trigger yet because counter reset.
      expect(engine.feed(55.0, now: const Duration(seconds: 3)), isNull);
      expect(engine.feed(55.0, now: const Duration(seconds: 4)), 17);

      // Deadband also resets stable counter.
      engine.recordApplied(
        17,
        now: const Duration(seconds: 4),
        wasRaise: false,
      );
      expect(engine.feed(60.0, now: const Duration(seconds: 10)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 11)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 12)), isNull);
      expect(
        engine.feed(deadbandFps, now: const Duration(seconds: 13)),
        isNull,
      );
      expect(engine.feed(60.0, now: const Duration(seconds: 14)), isNull);
    });

    test(
      'conservative ramp-down (100% FPS -> -1 W only after 4 consecutive samples)',
      () {
        final engine = createEngine();

        expect(engine.feed(60.0, now: const Duration(seconds: 1)), isNull);
        expect(engine.feed(60.0, now: const Duration(seconds: 2)), isNull);
        expect(engine.feed(60.0, now: const Duration(seconds: 3)), isNull);
        expect(engine.feed(60.0, now: const Duration(seconds: 4)), 14);
      },
    );

    test('cooldown after raise prevents immediate ramp-down oscillation', () {
      final engine = createEngine();

      // Trigger a raise at t = 2s.
      expect(engine.feed(55.0, now: const Duration(seconds: 1)), isNull);
      final raised = engine.feed(55.0, now: const Duration(seconds: 2));
      expect(raised, 17);
      engine.recordApplied(
        raised!,
        now: const Duration(seconds: 2),
        wasRaise: true,
      );

      // After settle (3s -> t = 5s) but before cooldown (8s -> t = 10s),
      // even 4+ consecutive 60 FPS samples must NOT step down.
      expect(engine.feed(60.0, now: const Duration(seconds: 5)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 6)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 7)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 8)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 9)), isNull);

      // At t = 10s (10 - 2 == 8s == cooldownAfterRaise), stepping down is allowed.
      expect(engine.feed(60.0, now: const Duration(seconds: 10)), 16);
    });

    test('settle window ignores samples immediately after a TDP write', () {
      final engine = createEngine();
      engine.recordApplied(
        17,
        now: const Duration(seconds: 10),
        wasRaise: true,
      );
      expect(engine.currentWatts, 17);

      // Within 3s settle window (t = 10s..12.9s), hard drops are ignored.
      expect(engine.feed(30.0, now: const Duration(seconds: 11)), isNull);
      expect(engine.feed(30.0, now: const Duration(seconds: 12)), isNull);
      expect(
        engine.feed(30.0, now: const Duration(milliseconds: 12999)),
        isNull,
      );

      // At t = 13s (3s elapsed), samples count again; still needs 2 samples.
      expect(engine.feed(30.0, now: const Duration(seconds: 13)), isNull);
      expect(engine.feed(30.0, now: const Duration(seconds: 14)), 20);
    });

    test('clamps adjustments to [minWatts, maxWatts]', () {
      // Upper bound clamping.
      final high = createEngine(maxWatts: 20, initialWatts: 19);
      expect(high.feed(40.0, now: const Duration(seconds: 1)), isNull);
      expect(high.feed(40.0, now: const Duration(seconds: 2)), 20);
      high.recordApplied(20, now: const Duration(seconds: 2), wasRaise: true);

      // Already at maxWatts -> returns null even on hard drops.
      expect(high.feed(40.0, now: const Duration(seconds: 6)), isNull);
      expect(high.feed(40.0, now: const Duration(seconds: 7)), isNull);

      // Lower bound clamping.
      final low = createEngine(maxWatts: 20, initialWatts: 9);
      for (var s = 1; s <= 3; s++) {
        expect(low.feed(60.0, now: Duration(seconds: s)), isNull);
      }
      expect(low.feed(60.0, now: const Duration(seconds: 4)), 8);
      low.recordApplied(8, now: const Duration(seconds: 4), wasRaise: false);

      // Already at minWatts -> returns null even on sustained 60 FPS.
      for (var s = 10; s <= 16; s++) {
        expect(low.feed(60.0, now: Duration(seconds: s)), isNull);
      }
    });

    test('resetSamples clears accumulated counters on pause/resume', () {
      final engine = createEngine();

      // Accumulate 1 drop sample before pause.
      expect(engine.feed(45.0, now: const Duration(seconds: 1)), isNull);
      engine.resetSamples();
      // After resume, a single drop sample must not trigger a raise.
      expect(engine.feed(45.0, now: const Duration(seconds: 2)), isNull);
      expect(engine.feed(45.0, now: const Duration(seconds: 3)), 18);

      // Accumulate 3 stable samples before pause.
      engine.resetSamples();
      expect(engine.feed(60.0, now: const Duration(seconds: 4)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 5)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 6)), isNull);
      engine.resetSamples();

      // After resume, requires a full 4 samples again.
      expect(engine.feed(60.0, now: const Duration(seconds: 7)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 8)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 9)), isNull);
      expect(engine.feed(60.0, now: const Duration(seconds: 10)), 14);
    });
  });

  group('AutoTdpState', () {
    test('AutoTdpIdle equality and hashCode', () {
      const a = AutoTdpIdle();
      const b = AutoTdpIdle();

      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('AutoTdpActive equality and hashCode', () {
      const a = AutoTdpActive(
        gameId: 'hades',
        currentWatts: 15,
        targetFps: 60,
        minWatts: 8,
        maxWatts: 25,
      );
      const b = AutoTdpActive(
        gameId: 'hades',
        currentWatts: 15,
        targetFps: 60,
        minWatts: 8,
        maxWatts: 25,
      );
      const diffWatts = AutoTdpActive(
        gameId: 'hades',
        currentWatts: 16,
        targetFps: 60,
        minWatts: 8,
        maxWatts: 25,
      );
      const diffGame = AutoTdpActive(
        gameId: 'celeste',
        currentWatts: 15,
        targetFps: 60,
        minWatts: 8,
        maxWatts: 25,
      );

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(diffWatts));
      expect(a, isNot(diffGame));
    });

    test('AutoTdpPaused equality and hashCode', () {
      const a = AutoTdpPaused(gameId: 'hades', lastWatts: 15, targetFps: 60);
      const b = AutoTdpPaused(gameId: 'hades', lastWatts: 15, targetFps: 60);
      const diff = AutoTdpPaused(gameId: 'hades', lastWatts: 12, targetFps: 60);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(diff));
    });

    test('distinct state variants are not equal', () {
      const AutoTdpState idle = AutoTdpIdle();
      const AutoTdpState active = AutoTdpActive(
        gameId: 'hades',
        currentWatts: 15,
        targetFps: 60,
        minWatts: 8,
        maxWatts: 25,
      );
      const AutoTdpState paused = AutoTdpPaused(
        gameId: 'hades',
        lastWatts: 15,
        targetFps: 60,
      );

      expect(idle, isNot(active));
      expect(idle, isNot(paused));
      expect(active, isNot(paused));
    });
  });
}
