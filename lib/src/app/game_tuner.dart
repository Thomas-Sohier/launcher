// The "Optimise this game" assistant: lowers the power limit two watts at a
// time while the player plays, and keeps the lowest one that holds the frame
// limit (or, without one, the pace of the start).
//
// Nothing is saved before the end: until then the limit is only written on the
// machine, and stopping gives the game its own profile back.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/in_game_notice.dart';
import 'package:switch_launcher/src/features/energy/models/game_tuning.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_settings.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_writer.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/on_screen_application.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/frame_rate_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final gameTunerProvider = NotifierProvider<GameTuner, GameTuning>(
  GameTuner.new,
);

class GameTuner extends Notifier<GameTuning> {
  /// Watts between two tries, then one to refine.
  static const stride = 2;

  /// Left to the machine after each change, figures ignored.
  static const settle = Duration(seconds: 5);

  /// Length of a try once settled; longer when the figures come slowly.
  static const window = Duration(seconds: 30);

  /// Playing for so long without enough figures: there are none to expect.
  static const patience = Duration(seconds: 90);

  static const minFigures = 3;

  /// Share of the pace a limit has to keep.
  static const heldShare = .95;

  /// Below this share, two figures are enough to give a limit up.
  static const lostShare = .85;

  final _onScreen = OnScreenApplication();
  String? _playing;
  _Run? _run;

  @override
  GameTuning build() {
    ref.onDispose(() => _run?.end());
    return const TuningIdle();
  }

  /// Fed by the shell from the lifecycle stream. A pause starts the current try
  /// again; the end of the game ends everything, its limits going with it.
  void observe(LifecycleSnapshot snapshot, {bool menuOverApplication = false}) {
    _playing = _onScreen.update(
      snapshot,
      menuOverApplication: menuOverApplication,
    );
    final run = _run;
    if (run == null) return;
    final alive = switch (snapshot) {
      FollowedSession(:final state, :final applicationId) =>
        !state.isTerminal && applicationId == run.gameId,
      NoSession() || PendingLaunch() => false,
    };
    if (!alive) {
      Log.perf.info('tuning "${run.gameId}": the game is gone');
      _finish(run, const TuningIdle());
    } else if (_playing != run.gameId) {
      run.meter?.restart();
    }
  }

  /// The game is in front, without the quick menu, which slows it down.
  bool _measurable(_Run run) =>
      _playing == run.gameId && ref.read(modalProvider) is! QuickMenuState;

  /// Starts on [gameId], or stops what is running.
  Future<void> toggle(String gameId) async {
    final run = _run;
    if (run == null) return _tune(_Run(gameId));
    await _giveBack(run);
    if (ref.mounted) _notify(ref.read(stringsProvider).text(stopped));
  }

  static const stopped = 'Optimisation stopped, former settings restored';
  static const started =
      'Optimisation started: close the menu and play a demanding scene';
  static const failed = 'Optimisation impossible: the power cannot be set';
  static const blind = 'Optimisation stopped: no frame rate was measured';
  static const interrupted =
      'Optimisation stopped: the power was changed meanwhile';

  Future<void> _tune(_Run run) async {
    _run = run;
    state = TuningRunning(run.gameId);
    final strings = ref.read(stringsProvider);
    try {
      final range = await _takeOver(run);
      if (_ended(run)) return;
      if (range == null) {
        await _giveBack(run);
        return _notify(strings.text(failed), error: true);
      }
      _notify(strings.text(started));
      final limit = (await ref.read(displayPerfPortProvider).read()).fpsLimit;
      if (_ended(run)) return;
      final first = await _measure(run);
      if (_ended(run)) return;
      if (first == null) return await _blind(run);
      if (limit != null && limit > 0 && first < limit * heldShare) {
        await _giveBack(run);
        return _notify(
          strings.tuningTooSlow(first.round(), limit, range.current),
        );
      }
      final goal = limit == null || limit == 0 ? first : limit.toDouble();
      final best = await _descend(run, range, goal);
      if (best == null || _ended(run)) return;
      await _keep(run, best);
      if (!ref.mounted) return;
      _finish(run, TuningDone(run.gameId, watts: best));
      _notify(strings.tuningDone(best, from: range.current, fps: goal.round()));
    } on Object catch (e) {
      Log.perf.warning('tuning "${run.gameId}" failed', e);
      if (_ended(run)) return;
      await _giveBack(run);
      if (ref.mounted) _notify(strings.text(failed), error: true);
    }
  }

  /// Null when the run ended on the way.
  Future<int?> _descend(_Run run, TdpRange range, double goal) async {
    var held = range.current;
    while (held > range.min) {
      final next = (held - stride).clamp(range.min, held);
      final ok = await _try(run, next, goal);
      if (ok == null) return null;
      if (ok) {
        held = next;
        continue;
      }
      if (held - next > 1) {
        final between = await _try(run, next + 1, goal);
        if (between == null) return null;
        if (between) held = next + 1;
      }
      break;
    }
    return await _write(run, held) ? held : null;
  }

  /// Whether [watts] keeps [goal]; null when the run ended.
  Future<bool?> _try(_Run run, int watts, double goal) async {
    if (!await _write(run, watts)) return null;
    final fps = await _measure(run, goal: goal);
    if (_ended(run)) return null;
    if (fps == null) {
      await _blind(run);
      return null;
    }
    Log.perf.info(
      'tuning "${run.gameId}": $watts W, ${fps.toStringAsFixed(1)} fps '
      'for ${goal.toStringAsFixed(1)}',
    );
    return fps >= goal * heldShare;
  }

  Future<void> _blind(_Run run) async {
    await _giveBack(run);
    if (ref.mounted) _notify(ref.read(stringsProvider).text(blind));
  }

  /// Puts the machine in the mode that has a power limit, the automatic caps
  /// leaving it alone. Null when it has none.
  Future<TdpRange?> _takeOver(_Run run) {
    final applier = ref.read(perfProfileApplierProvider);
    final quick = ref.read(quickSettingsPortProvider);
    final delay = ref.read(quickDelayProvider);
    return applier.serialize(() async {
      await applier.begin(run.gameId);
      final before = await quick.read();
      var range = before.tdp;
      if (range == null && before.profiles.contains(customProfile)) {
        range = await enableCustomTdp(
          quick,
          delay,
          previousProfile: before.profile,
        );
      }
      if (range == null) return null;
      _fields.forEach(applier.markTouched);
      run
        ..custom = before.profiles.contains(customProfile)
        ..written = range.current;
      return range;
    });
  }

  static const _fields = {PerfField.performanceProfile, PerfField.tdpWatts};

  /// False when the run ended, also because someone else moved the limit: the
  /// player's choice stays.
  Future<bool> _write(_Run run, int watts) async {
    final quick = ref.read(quickSettingsPortProvider);
    final ours = await ref.read(perfProfileApplierProvider).serialize(() async {
      if (_ended(run)) return true;
      final now = (await quick.readTdp())?.current;
      if (now != run.written) return false;
      if (now != watts) await quick.setTdp(watts);
      run.written = watts;
      return true;
    });
    if (_ended(run)) return false;
    if (!ours) {
      _finish(run, const TuningIdle());
      _notify(ref.read(stringsProvider).text(interrupted));
      return false;
    }
    state = TuningRunning(run.gameId, watts: watts);
    return true;
  }

  Future<double?> _measure(_Run run, {double? goal}) async {
    final meter = run.meter = _Meter(
      ref.read(frameRatePortProvider).watch(),
      ready: () => _measurable(run),
      lostUnder: goal == null ? null : goal * lostShare,
    );
    final fps = await meter.result;
    if (identical(run.meter, meter)) run.meter = null;
    return fps;
  }

  Future<void> _keep(_Run run, int watts) => ref
      .read(perfProfileApplierProvider)
      .serialize(
        () => ref.read(perfSettingsProvider).target(run.gameId).record({
          if (run.custom) PerfField.performanceProfile: customProfile,
          PerfField.tdpWatts: watts,
        }),
      );

  /// Ends [run] and puts the profile of the game back in force, automatic caps
  /// included.
  Future<void> _giveBack(_Run run) async {
    final touched = run.written != null;
    _finish(run, const TuningIdle());
    if (!touched) return;
    await ref
        .read(perfProfileApplierProvider)
        .reapply(run.gameId, fields: _fields);
  }

  bool _ended(_Run run) => !ref.mounted || !identical(_run, run);

  void _finish(_Run run, GameTuning next) {
    run.end();
    if (!identical(_run, run)) return;
    _run = null;
    state = next;
    // The menu shows the profile of the game when it opens again.
    if (next is TuningDone && ref.read(modalProvider) is QuickMenuState) {
      unawaited(ref.read(perfMenuProvider.notifier).refreshLive());
    }
  }

  void _notify(String message, {bool error = false}) =>
      ref.read(inGameNoticeProvider).show((
        message: message,
        percent: ref.read(batteryStatusProvider)?.percent ?? 100,
        critical: false,
        severity: error ? ToastSeverity.error : ToastSeverity.info,
        topic: 'tuning',
      ));
}

/// One optimisation, from the press to its end.
class _Run {
  _Run(this.gameId);

  final String gameId;
  _Meter? meter;

  /// The mode with a power limit has to be saved with it.
  bool custom = false;

  /// The limit this run left on the machine; null before the first one.
  int? written;

  void end() => meter?.stop();
}

/// The average frame rate of one try. Figures received while the game is not
/// [ready] start it again.
class _Meter {
  _Meter(Stream<double> figures, {required this.ready, this.lostUnder}) {
    _figures = figures.listen(
      _add,
      onError: (Object _) => _complete(null),
      onDone: () => _complete(null),
    );
    restart();
  }

  final bool Function() ready;
  final double? lostUnder;
  final _result = Completer<double?>();
  late final StreamSubscription<double> _figures;
  final _kept = <double>[];
  Timer? _phase;
  Timer? _patience;
  _Phase _at = _Phase.settling;

  /// Null when no figure came, or once stopped.
  Future<double?> get result => _result.future;

  void restart() {
    if (_result.isCompleted) return;
    _kept.clear();
    _at = _Phase.settling;
    _phase?.cancel();
    _patience?.cancel();
    _phase = Timer(GameTuner.settle, () {
      // The figure on its way still counts frames of before.
      _at = _Phase.stale;
      _phase = Timer(GameTuner.window, () {
        _at = _Phase.enough;
        _finishIfEnough();
      });
    });
    _patience = Timer(
      GameTuner.patience,
      () => ready() ? _complete(null) : restart(),
    );
  }

  void _add(double fps) {
    if (!ready()) return restart();
    switch (_at) {
      case _Phase.settling:
        return;
      case _Phase.stale:
        _at = _Phase.measuring;
        return;
      case _Phase.measuring || _Phase.enough:
        _kept.add(fps);
    }
    if (lostUnder case final floor?
        when _kept.length >= 2 && _kept.every((fps) => fps < floor)) {
      return _complete(_average);
    }
    _finishIfEnough();
  }

  double get _average => _kept.reduce((a, b) => a + b) / _kept.length;

  void _finishIfEnough() {
    if (_at == _Phase.enough && _kept.length >= GameTuner.minFigures) {
      _complete(_average);
    }
  }

  void stop() => _complete(null);

  void _complete(double? fps) {
    if (_result.isCompleted) return;
    _phase?.cancel();
    _patience?.cancel();
    unawaited(_figures.cancel());
    _result.complete(fps);
  }
}

enum _Phase { settling, stale, measuring, enough }
