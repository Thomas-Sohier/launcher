import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/game_tuner.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/energy/application/frame_rate_port.dart';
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
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// A console whose game reaches [paceAt] frames per second, a figure every
/// five seconds.
class _Console extends UnsupportedQuickSettings implements FrameRatePort {
  _Console({required this.paceAt, this.limit = 40, this.mode = 'custom'});

  final double Function(int watts) paceAt;
  final int limit;
  String mode;
  TdpRange range = const TdpRange(min: 5, max: 30, current: 15);
  final written = <int>[];
  int listeners = 0;
  bool silent = false;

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

  @override
  Stream<double> watch() {
    Timer? timer;
    late final StreamController<double> figures;
    figures = StreamController(
      onListen: () {
        listeners++;
        timer = Timer.periodic(const Duration(seconds: 5), (_) {
          final pace = paceAt(range.current);
          if (!silent) figures.add(limit > 0 && pace > limit ? 40 : pace);
        });
      },
      onCancel: () {
        listeners--;
        timer?.cancel();
        unawaited(figures.close());
      },
    );
    return figures.stream;
  }
}

class _Display extends UnsupportedDisplayPerf {
  _Display(this.fps);

  final int fps;

  @override
  Future<DisplayPerfState> read() async => DisplayPerfState(fpsLimit: fps);
}

class _Window implements GuideWindowPlatform {
  @override
  Future<int> create() async => 1;
  @override
  Future<void> show() async {}
  @override
  Future<void> showNotice() async {}
  @override
  Future<void> hide() async {}
}

const _playing = FollowedSession(
  state: LifecycleState.running,
  applicationId: 'prey',
  title: 'Prey',
);
const _paused = FollowedSession(
  state: LifecycleState.paused,
  applicationId: 'prey',
  title: 'Prey',
  guideState: GuideSessionState.open,
);

class _Bench {
  _Bench(this.async, this.console, {PerfProfiles profiles = PerfProfiles.empty})
    : store = MemoryPerfProfileStore(profiles) {
    container = ProviderContainer(
      overrides: [
        quickSettingsPortProvider.overrideWithValue(console),
        frameRatePortProvider.overrideWithValue(console),
        displayPerfPortProvider.overrideWithValue(_Display(console.limit)),
        perfProfileStoreProvider.overrideWithValue(store),
        guideWindowPlatformProvider.overrideWithValue(_Window()),
        launcherUiHiddenProvider.overrideWithValue(true),
        stringsProvider.overrideWithValue(const AppStrings('en')),
      ],
    );
    container.listen(toastProvider, (_, toast) {
      if (toast != null) messages.add(toast.message);
    });
    tuner.observe(_playing);
    unawaited(tuner.toggle('prey'));
    async.flushMicrotasks();
  }

  final FakeAsync async;
  final _Console console;
  final MemoryPerfProfileStore store;
  late final ProviderContainer container;
  final messages = <String>[];

  GameTuner get tuner => container.read(gameTunerProvider.notifier);
  GameTuning get state => container.read(gameTunerProvider);
  GamePerfProfile? get saved => store.profiles.apps['prey'];

  void play(Duration time) => async.elapse(time);

  void close() {
    container.dispose();
    async.flushTimers();
    expect(console.listeners, 0);
  }
}

void main() {
  void bench(
    String name,
    _Console Function() console,
    void Function(_Bench bench) body, {
    PerfProfiles profiles = PerfProfiles.empty,
  }) => test(
    name,
    () => fakeAsync((async) {
      final bench = _Bench(async, console(), profiles: profiles);
      body(bench);
      bench.close();
    }),
  );

  bench(
    'keeps the lowest limit that holds the frame limit',
    // 38 frames of 40 need 10 W.
    () => _Console(paceAt: (watts) => watts * 3.8),
    (bench) {
      expect(bench.state, isA<TuningRunning>());
      expect(bench.saved, isNull);
      bench.play(const Duration(minutes: 6));
      expect(bench.state, const TuningDone('prey', watts: 10));
      expect(bench.console.range.current, 10);
      expect(bench.saved?.tdpWatts, 10);
      expect(bench.saved?.performanceProfile, 'custom');
      expect(bench.messages.last, '10 W are enough for 40 FPS (was 15 W)');
    },
  );

  bench(
    'goes down to the lowest limit of the machine',
    () => _Console(paceAt: (_) => 60),
    (bench) {
      bench.play(const Duration(minutes: 6));
      expect(bench.state, const TuningDone('prey', watts: 5));
    },
  );

  bench(
    'without frame limit, keeps the pace of the start',
    () => _Console(limit: 0, paceAt: (watts) => watts >= 12 ? 50 : 30),
    (bench) {
      bench.play(const Duration(minutes: 6));
      expect(bench.state, const TuningDone('prey', watts: 12));
    },
  );

  bench(
    'says when the limit is already out of reach, and saves nothing',
    () => _Console(paceAt: (_) => 31),
    (bench) {
      bench.play(const Duration(minutes: 1));
      expect(bench.state, const TuningIdle());
      expect(bench.saved, isNull);
      expect(bench.messages.last, startsWith('The game holds 31 of 40 FPS'));
    },
  );

  bench(
    'switches to the custom mode, given back when stopped',
    () => _Console(paceAt: (_) => 60, mode: 'balanced'),
    (bench) {
      expect(bench.console.mode, 'custom');
      bench.play(const Duration(minutes: 1));
      expect(bench.console.range.current, lessThan(15));
      unawaited(bench.tuner.toggle('prey'));
      bench.async.flushMicrotasks();
      expect(bench.state, const TuningIdle());
      expect(bench.console.mode, 'balanced');
      expect(bench.console.listeners, 0);
      expect(bench.saved, isNull);
      expect(bench.messages.last, GameTuner.stopped);
    },
  );

  bench(
    'stopped, the limit of the profile comes back',
    () => _Console(paceAt: (_) => 60),
    (bench) {
      bench.play(const Duration(minutes: 1));
      expect(bench.console.range.current, lessThan(15));
      unawaited(bench.tuner.toggle('prey'));
      bench.async.flushMicrotasks();
      expect(bench.console.range.current, 12);
    },
    profiles: const PerfProfiles(apps: {'prey': GamePerfProfile(tdpWatts: 12)}),
  );

  bench(
    'a pause starts the current try again',
    () => _Console(paceAt: (_) => 60),
    (bench) {
      bench.play(const Duration(seconds: 25));
      bench.tuner.observe(_paused);
      bench.play(const Duration(minutes: 10));
      expect(bench.console.written, isEmpty);
      bench.tuner.observe(_playing);
      bench.play(const Duration(seconds: 25));
      expect(bench.console.written, isEmpty);
      bench.play(const Duration(seconds: 20));
      expect(bench.console.written, [13]);
    },
  );

  bench(
    'nothing is measured under the quick menu',
    () => _Console(paceAt: (_) => 60),
    (bench) {
      bench.container
          .read(modalProvider.notifier)
          .show(const QuickMenuState(tab: QuickMenuTab.performance));
      bench.play(const Duration(minutes: 5));
      expect(bench.console.written, isEmpty);
      bench.container.read(modalProvider.notifier).hide();
      bench.play(const Duration(minutes: 1));
      expect(bench.console.written, [13]);
    },
  );

  bench(
    'a limit moved by the player stays',
    () => _Console(paceAt: (_) => 60),
    (bench) {
      bench.play(const Duration(seconds: 20));
      bench.console.range = bench.console.range.withCurrent(20);
      bench.play(const Duration(minutes: 1));
      expect(bench.state, const TuningIdle());
      expect(bench.console.range.current, 20);
      expect(bench.messages.last, GameTuner.interrupted);
    },
  );

  bench(
    'ends with the game, without a word',
    () => _Console(paceAt: (_) => 60),
    (bench) {
      bench.play(const Duration(minutes: 1));
      final said = bench.messages.length;
      bench.tuner.observe(const NoSession());
      bench.async.flushMicrotasks();
      expect(bench.state, const TuningIdle());
      expect(bench.messages, hasLength(said));
      expect(bench.console.listeners, 0);
    },
  );

  bench(
    'gives up when no figure comes',
    () => _Console(paceAt: (_) => 60)..silent = true,
    (bench) {
      bench.play(const Duration(minutes: 2));
      expect(bench.state, const TuningIdle());
      expect(bench.messages.last, GameTuner.blind);
    },
  );
}
