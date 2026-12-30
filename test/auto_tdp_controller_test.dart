import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/auto_tdp_controller.dart';
import 'package:switch_launcher/src/app/game_tuner.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/energy/application/frame_rate_port.dart';
import 'package:switch_launcher/src/features/energy/models/auto_tdp_state.dart';
import 'package:switch_launcher/src/features/energy/models/game_tuning.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/frame_rate_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/ui_visibility_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

class _FakeConsole extends UnsupportedQuickSettings implements FrameRatePort {
  _FakeConsole({
    this.mode = 'custom',
    this.range = const TdpRange(min: 5, max: 30, current: 15),
  });

  String mode;
  TdpRange range;
  final written = <int>[];
  int listeners = 0;
  StreamController<double>? _fpsController;

  TdpRange? get _tdp => mode == 'custom' ? range : null;

  @override
  Future<TdpRange?> readTdp() async => _tdp;

  @override
  Future<QuickSettings> read() async => QuickSettings(
    profiles: const ['balanced', 'custom'],
    profile: mode,
    tdp: _tdp,
  );

  @override
  Future<void> setPerformanceProfile(String id) async => mode = id;

  @override
  Future<void> setTdp(int watts) async {
    range = range.withCurrent(watts);
    written.add(watts);
  }

  @override
  bool get isSupported => true;

  void emitFps(double fps) {
    _fpsController?.add(fps);
  }

  @override
  Stream<double> watch() {
    late final StreamController<double> controller;
    controller = StreamController<double>(
      onListen: () {
        listeners++;
        _fpsController = controller;
      },
      onCancel: () {
        listeners--;
        if (identical(_fpsController, controller)) {
          _fpsController = null;
        }
        unawaited(controller.close());
      },
    );
    return controller.stream;
  }
}

class _FakeDisplay extends UnsupportedDisplayPerf {
  _FakeDisplay(this.fpsLimit);

  int? fpsLimit;

  @override
  Future<DisplayPerfState> read() async => DisplayPerfState(fpsLimit: fpsLimit);

  @override
  Future<void> setFpsLimit(int fps) async {
    fpsLimit = fps;
  }
}

class _FakeWindow implements GuideWindowPlatform {
  @override
  Future<int> create() async => 1;
  @override
  Future<void> show() async {}
  @override
  Future<void> showNotice() async {}
  @override
  Future<void> hide() async {}
}

const _starting = FollowedSession(
  state: LifecycleState.starting,
  applicationId: 'hades',
  title: 'Hades',
);
const _playing = FollowedSession(
  state: LifecycleState.running,
  applicationId: 'hades',
  title: 'Hades',
);
const _realtimeGuideOpen = FollowedSession(
  state: LifecycleState.running,
  applicationId: 'hades',
  title: 'Hades',
  guideState: GuideSessionState.open,
);
const _retained = FollowedSession(
  state: LifecycleState.running,
  applicationId: 'hades',
  title: 'Hades',
  guideState: GuideSessionState.retained,
);
const _paused = FollowedSession(
  state: LifecycleState.paused,
  applicationId: 'hades',
  title: 'Hades',
  guideState: GuideSessionState.open,
);
const _stopped = FollowedSession(
  state: LifecycleState.stopped,
  applicationId: 'hades',
  title: 'Hades',
);

class _Bench {
  _Bench(
    this.async,
    this.console, {
    int? fpsLimit = 60,
    PerfProfiles profiles = const PerfProfiles(
      apps: {
        'hades': GamePerfProfile(
          autoTdpEnabled: true,
          autoTdpMinWatts: 8,
          tdpWatts: 25,
        ),
      },
    ),
  }) : store = MemoryPerfProfileStore(profiles),
       display = _FakeDisplay(fpsLimit) {
    container = ProviderContainer(
      overrides: [
        autoTdpClockProvider.overrideWithValue(() => async.elapsed),
        quickSettingsPortProvider.overrideWithValue(console),
        frameRatePortProvider.overrideWithValue(console),
        displayPerfPortProvider.overrideWithValue(display),
        perfProfileStoreProvider.overrideWithValue(store),
        guideWindowPlatformProvider.overrideWithValue(_FakeWindow()),
        launcherUiHiddenProvider.overrideWithValue(true),
        stringsProvider.overrideWithValue(const AppStrings('en')),
      ],
    );
  }

  final FakeAsync async;
  final _FakeConsole console;
  final _FakeDisplay display;
  final MemoryPerfProfileStore store;
  late final ProviderContainer container;

  AutoTdpController get controller =>
      container.read(autoTdpControllerProvider.notifier);
  AutoTdpState get state => container.read(autoTdpControllerProvider);

  void emitFps(double fps, {Duration step = const Duration(seconds: 1)}) {
    async.elapse(step);
    console.emitFps(fps);
    async.flushMicrotasks();
  }

  void close() {
    container.dispose();
    async.flushTimers();
    expect(console.listeners, 0);
  }
}

void main() {
  void runBench(
    String name,
    void Function(_Bench bench) body, {
    _FakeConsole Function()? console,
    int? fpsLimit = 60,
    PerfProfiles profiles = const PerfProfiles(
      apps: {
        'hades': GamePerfProfile(
          autoTdpEnabled: true,
          autoTdpMinWatts: 8,
          tdpWatts: 25,
        ),
      },
    ),
  }) => test(
    name,
    () => fakeAsync((async) {
      final bench = _Bench(
        async,
        console?.call() ?? _FakeConsole(),
        fpsLimit: fpsLimit,
        profiles: profiles,
      );
      body(bench);
      bench.close();
    }),
  );

  runBench(
    'activates when autoTdpEnabled is true, ramps up on drops and steps down on stable FPS',
    (bench) {
      expect(bench.state, const AutoTdpIdle());

      bench.controller.observe(_playing);
      bench.async.flushMicrotasks();

      expect(
        bench.state,
        const AutoTdpActive(
          gameId: 'hades',
          currentWatts: 15,
          targetFps: 60,
          minWatts: 8,
          maxWatts: 25,
        ),
      );
      expect(bench.console.listeners, 1);

      // Mild FPS drop (< 96% of 60 = 57.6) for 2 samples -> +2 W (15 -> 17).
      bench.emitFps(55.0);
      expect(bench.console.written, isEmpty);
      bench.emitFps(55.0);
      expect(bench.console.written, [17]);
      expect(
        bench.state,
        const AutoTdpActive(
          gameId: 'hades',
          currentWatts: 17,
          targetFps: 60,
          minWatts: 8,
          maxWatts: 25,
        ),
      );

      // Wait out settle (3s) + cooldown after raise (8s total since t=2s -> t=10s)
      // and feed 4 consecutive stable 60 FPS samples -> -1 W (17 -> 16).
      bench.async.elapse(const Duration(seconds: 4));
      bench.emitFps(60.0); // t=7s (within cooldown, counts toward stable)
      bench.emitFps(60.0); // t=8s
      bench.emitFps(60.0); // t=9s
      expect(bench.console.written, [17]);
      bench.emitFps(60.0); // t=10s (cooldown elapsed, 4th sample -> 16 W)
      expect(bench.console.written, [17, 16]);
      expect(
        bench.state,
        const AutoTdpActive(
          gameId: 'hades',
          currentWatts: 16,
          targetFps: 60,
          minWatts: 8,
          maxWatts: 25,
        ),
      );
    },
  );

  runBench(
    'does not start on LifecycleState.starting or retained, activates on running',
    (bench) {
      bench.controller.observe(_starting);
      bench.async.flushMicrotasks();
      expect(bench.state, const AutoTdpIdle());
      expect(bench.console.listeners, 0);

      bench.controller.observe(_retained);
      bench.async.flushMicrotasks();
      expect(bench.state, const AutoTdpIdle());
      expect(bench.console.listeners, 0);

      bench.controller.observe(_playing);
      bench.async.flushMicrotasks();
      expect(bench.state, isA<AutoTdpActive>());
      expect(bench.console.listeners, 1);
    },
  );

  runBench(
    'does not bypass PerfProfileApplier.apply and reads display after apply',
    (bench) {
      final applier = bench.container.read(perfProfileApplierProvider);
      // Simulate Home's 60 FPS cap before launching a 45 FPS game.
      bench.display.fpsLimit = 60;

      // SessionFollower queues applier.apply right before autoTdp.observe.
      unawaited(applier.apply('hades'));
      bench.controller.observe(_playing);
      bench.async.flushMicrotasks();

      expect(applier.appliedId, 'hades');
      expect(bench.display.fpsLimit, 45);
      expect(
        bench.state,
        const AutoTdpActive(
          gameId: 'hades',
          currentWatts: 25,
          targetFps: 45,
          minWatts: 8,
          maxWatts: 25,
        ),
      );
    },
    profiles: const PerfProfiles(
      apps: {
        'hades': GamePerfProfile(
          autoTdpEnabled: true,
          autoTdpMinWatts: 8,
          tdpWatts: 25,
          fpsLimit: 45,
        ),
      },
    ),
  );

  runBench(
    'enables custom TDP mode on startup when machine is in another profile',
    (bench) {
      bench.controller.observe(_playing);
      bench.async.flushMicrotasks();

      expect(bench.console.mode, 'custom');
      expect(bench.state, isA<AutoTdpActive>());
    },
    console: () => _FakeConsole(mode: 'balanced'),
  );

  runBench(
    'clamps initial hardware TDP into [minWatts, maxWatts] so UI and hardware match',
    (bench) {
      bench.controller.observe(_playing);
      bench.async.flushMicrotasks();

      expect(bench.console.written, [25]);
      expect(bench.console.range.current, 25);
      expect(
        bench.state,
        const AutoTdpActive(
          gameId: 'hades',
          currentWatts: 25,
          targetFps: 60,
          minWatts: 8,
          maxWatts: 25,
        ),
      );
    },
    console: () =>
        _FakeConsole(range: const TdpRange(min: 5, max: 30, current: 29)),
  );

  runBench('falls back to default target FPS when display has no fpsLimit', (
    bench,
  ) {
    bench.controller.observe(_playing);
    bench.async.flushMicrotasks();

    expect(
      bench.state,
      const AutoTdpActive(
        gameId: 'hades',
        currentWatts: 15,
        targetFps: 60,
        minWatts: 8,
        maxWatts: 25,
      ),
    );
  }, fpsLimit: 0);

  runBench(
    'pauses when Guide opens over a running realtime app, resets samples, and resumes on close',
    (bench) {
      bench.controller.observe(_playing);
      bench.async.flushMicrotasks();
      expect(bench.state, isA<AutoTdpActive>());

      // Accumulate 1 drop sample before opening Guide.
      bench.emitFps(48.0);
      expect(bench.console.written, isEmpty);

      // Guide opens while app stays running (realtime profile).
      bench.controller.observe(_realtimeGuideOpen);
      expect(
        bench.state,
        const AutoTdpPaused(gameId: 'hades', lastWatts: 15, targetFps: 60),
      );

      // FPS drops while Guide is open must be ignored.
      bench.emitFps(30.0);
      bench.emitFps(30.0);
      expect(bench.console.written, isEmpty);

      // Guide closes -> resumes cleanly.
      bench.controller.observe(_playing);
      expect(bench.state, isA<AutoTdpActive>());

      // Because samples were reset on pause, 1 drop sample must NOT trigger yet.
      bench.emitFps(48.0);
      expect(bench.console.written, isEmpty);
      // 2nd drop sample after resume triggers hard drop (+3 W -> 18 W).
      bench.emitFps(48.0);
      expect(bench.console.written, [18]);
    },
  );

  runBench('pauses when game is paused or QuickMenu opens, resumes cleanly', (
    bench,
  ) {
    bench.controller.observe(_playing);
    bench.async.flushMicrotasks();
    expect(bench.state, isA<AutoTdpActive>());

    // Game paused by Guide overlay.
    bench.controller.observe(_paused);
    expect(
      bench.state,
      const AutoTdpPaused(gameId: 'hades', lastWatts: 15, targetFps: 60),
    );

    bench.controller.observe(_playing);
    expect(bench.state, isA<AutoTdpActive>());

    // QuickMenu modal opens.
    bench.container
        .read(modalProvider.notifier)
        .show(const QuickMenuState(tab: QuickMenuTab.performance));
    expect(bench.state, isA<AutoTdpPaused>());

    bench.container.read(modalProvider.notifier).hide();
    expect(bench.state, isA<AutoTdpActive>());
  });

  runBench(
    'updates engine live when fpsLimit or autoTdpMinWatts changes mid-game',
    (bench) {
      bench.controller.observe(_playing);
      bench.async.flushMicrotasks();
      expect(
        bench.state,
        const AutoTdpActive(
          gameId: 'hades',
          currentWatts: 15,
          targetFps: 60,
          minWatts: 8,
          maxWatts: 25,
        ),
      );

      // Lower fpsLimit to 40 and raise minWatts to 10 mid-game.
      final notifier = bench.container.read(perfProfilesProvider.notifier);
      unawaited(notifier.setGameField('hades', PerfField.fpsLimit, 40));
      bench.async.flushMicrotasks();
      expect(
        bench.state,
        const AutoTdpActive(
          gameId: 'hades',
          currentWatts: 15,
          targetFps: 40,
          minWatts: 8,
          maxWatts: 25,
        ),
      );

      unawaited(notifier.setGameField('hades', PerfField.autoTdpMinWatts, 10));
      bench.async.flushMicrotasks();
      expect(
        bench.state,
        const AutoTdpActive(
          gameId: 'hades',
          currentWatts: 15,
          targetFps: 40,
          minWatts: 10,
          maxWatts: 25,
        ),
      );

      // 38 FPS is within 95% of 40 (< 96%), so 2 samples ramp up from 15 -> 17 W.
      bench.emitFps(38.0);
      bench.emitFps(38.0);
      expect(bench.console.written, [17]);
    },
  );

  runBench(
    'pauses cleanly during EcoCap without yielding permanently, resumes when EcoCap clears',
    (bench) {
      final applier = bench.container.read(perfProfileApplierProvider);
      unawaited(applier.apply('hades'));
      bench.controller.observe(_playing);
      bench.async.flushMicrotasks();
      expect(bench.state, isA<AutoTdpActive>());
      expect(bench.console.range.current, 25);

      // Battery Eco activates mid-game, lowering TDP to 10 W.
      unawaited(applier.applyEcoCap(tdpWatts: 10, fpsLimit: 40));
      bench.async.flushMicrotasks();

      expect(applier.isEcoCapActive, isTrue);
      expect(bench.console.range.current, 10);
      expect(bench.state, isA<AutoTdpPaused>());

      // FPS drops while EcoCap is active must be ignored and must not yield.
      bench.emitFps(30.0);
      bench.emitFps(30.0);
      expect(bench.console.range.current, 10);
      expect(bench.state, isA<AutoTdpPaused>());

      // EcoCap clears -> applier restores 25 W and Auto-TDP resumes active!
      unawaited(applier.clearEcoCap());
      bench.async.flushMicrotasks();

      expect(applier.isEcoCapActive, isFalse);
      expect(bench.console.range.current, 25);
      expect(
        bench.state,
        const AutoTdpActive(
          gameId: 'hades',
          currentWatts: 25,
          targetFps: 60,
          minWatts: 8,
          maxWatts: 25,
        ),
      );
    },
  );

  runBench('yields immediately when user manually changes TDP on the machine', (
    bench,
  ) {
    bench.controller.observe(_playing);
    bench.async.flushMicrotasks();
    expect(bench.state, isA<AutoTdpActive>());

    // User manually sets TDP to 22 W on the console.
    bench.console.range = bench.console.range.withCurrent(22);

    // Trigger an Auto-TDP adjustment attempt.
    bench.emitFps(48.0);
    bench.emitFps(48.0);

    // Auto-TDP must yield without overwriting 22 W.
    expect(bench.console.written, isEmpty);
    expect(bench.console.range.current, 22);
    expect(bench.state, const AutoTdpIdle());
    expect(bench.console.listeners, 0);

    // Subsequent lifecycle snapshots for the same game must not restart it.
    bench.controller.observe(_playing);
    bench.async.flushMicrotasks();
    expect(bench.state, const AutoTdpIdle());
  });

  runBench('stops cleanly when game session terminates or returns to home', (
    bench,
  ) {
    bench.controller.observe(_playing);
    bench.async.flushMicrotasks();
    expect(bench.state, isA<AutoTdpActive>());
    expect(bench.console.listeners, 1);

    bench.controller.observe(_stopped);
    bench.async.flushMicrotasks();
    expect(bench.state, const AutoTdpIdle());
    expect(bench.console.listeners, 0);

    // Start again, then end via NoSession.
    bench.controller.observe(_playing);
    bench.async.flushMicrotasks();
    expect(bench.state, isA<AutoTdpActive>());

    bench.controller.observe(const NoSession());
    bench.async.flushMicrotasks();
    expect(bench.state, const AutoTdpIdle());
    expect(bench.console.listeners, 0);
  });

  runBench(
    'stays idle when autoTdpEnabled is false or unset',
    (bench) {
      bench.controller.observe(_playing);
      bench.async.flushMicrotasks();

      expect(bench.state, const AutoTdpIdle());
      expect(bench.console.listeners, 0);
    },
    profiles: const PerfProfiles(
      apps: {'hades': GamePerfProfile(autoTdpEnabled: false, tdpWatts: 18)},
    ),
  );

  runBench('stops cleanly when autoTdpEnabled is toggled off mid-game', (
    bench,
  ) {
    bench.controller.observe(_playing);
    bench.async.flushMicrotasks();
    expect(bench.state, isA<AutoTdpActive>());

    unawaited(
      bench.container
          .read(perfProfilesProvider.notifier)
          .setGameField('hades', PerfField.autoTdpEnabled, false),
    );
    bench.async.flushMicrotasks();

    expect(bench.state, const AutoTdpIdle());
    expect(bench.console.listeners, 0);
  });

  runBench('does not conflict when GameTuner is running', (bench) {
    bench.controller.observe(_playing);
    bench.async.flushMicrotasks();
    expect(bench.state, isA<AutoTdpActive>());

    // Start GameTuner while Auto-TDP is active.
    final tuner = bench.container.read(gameTunerProvider.notifier);
    tuner.observe(_playing);
    unawaited(tuner.toggle('hades'));
    bench.async.flushMicrotasks();

    expect(bench.container.read(gameTunerProvider), isA<TuningRunning>());
    expect(bench.state, const AutoTdpIdle());

    // Observing the running game while GameTuner is active must not restart
    // Auto-TDP.
    bench.controller.observe(_playing);
    bench.async.flushMicrotasks();
    expect(bench.state, const AutoTdpIdle());

    // Clean up GameTuner before closing.
    tuner.observe(const NoSession());
    bench.async.flushMicrotasks();
  });
}
