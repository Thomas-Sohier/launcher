// Continuous dynamic Auto-TDP controller wired to the live game lifecycle.
//
// Feeds live FPS readings into [AutoTdpEngine] while a game with Auto-TDP
// enabled is actively on screen, pauses and resets sample history whenever the
// game is covered, paused, or capped by Battery Eco, yields immediately if the
// user manually changes TDP or starts [GameTuner], and cleans up when the
// session ends.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/game_tuner.dart';
import 'package:switch_launcher/src/features/energy/models/auto_tdp_engine.dart';
import 'package:switch_launcher/src/features/energy/models/auto_tdp_state.dart';
import 'package:switch_launcher/src/features/energy/models/game_tuning.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_writer.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/on_screen_application.dart';
import 'package:switch_launcher/src/providers/frame_rate_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// Monotonic elapsed clock used by [AutoTdpController].
///
/// Defaults to a [Stopwatch]. Tests override this provider with a fake clock
/// (such as `fake_async`'s `elapsed`) for deterministic timing.
final autoTdpClockProvider = Provider<Duration Function()>((ref) {
  final watch = Stopwatch()..start();
  ref.onDispose(watch.stop);
  return () => watch.elapsed;
});

final autoTdpControllerProvider =
    NotifierProvider<AutoTdpController, AutoTdpState>(AutoTdpController.new);

class AutoTdpController extends Notifier<AutoTdpState> {
  static const _defaultConfig = AutoTdpConfig();

  final _onScreen = OnScreenApplication();
  _ObservedTarget _target = const _NoTarget();
  _YieldStatus _yieldStatus = const _NotYielded();
  _Session? _session;

  @override
  AutoTdpState build() {
    final applier = ref.read(perfProfileApplierProvider);
    final removeApplierListener = applier.addMutatedListener(_onApplierMutated);
    ref.onDispose(() {
      removeApplierListener();
      _disposeSession();
    });
    ref.listen(gameTunerProvider, (_, next) {
      if (next is TuningRunning) {
        _stop();
      }
    });
    ref.listen(perfProfilesProvider, (_, next) {
      final target = _target;
      if (target is! _SessionTarget) return;
      final profiles = next.value;
      if (profiles == null) return;
      final profile = profiles.effectiveFor(target.gameId);
      if (profile.autoTdpEnabled != true) {
        if (_isYieldedFor(target.gameId)) {
          _yieldStatus = const _NotYielded();
        }
        _stop();
        return;
      }
      final session = _session;
      if (session != null && session.gameId == target.gameId) {
        unawaited(_reconfigureSession(session, profile));
        return;
      }
      if (target.canActivate &&
          !_isYieldedFor(target.gameId) &&
          ref.read(gameTunerProvider) is! TuningRunning) {
        _beginSession(target.gameId, profile);
      }
    });
    ref.listen(modalProvider, (_, _) => _syncPauseState());
    return const AutoTdpIdle();
  }

  /// Fed by the shell from the lifecycle stream.
  void observe(LifecycleSnapshot snapshot) {
    final onScreenApp = _onScreen.update(snapshot);
    final nextTarget = switch (snapshot) {
      FollowedSession(:final state, :final guideState, :final applicationId)
          when !state.isTerminal =>
        _SessionTarget(
          gameId: applicationId,
          guideState: guideState,
          onScreen: onScreenApp == applicationId,
          canActivate:
              guideState != GuideSessionState.retained &&
              (state == LifecycleState.running ||
                  state == LifecycleState.resuming),
        ),
      NoSession() || PendingLaunch() || FollowedSession() => const _NoTarget(),
    };
    _target = nextTarget;

    switch (nextTarget) {
      case _NoTarget():
        _yieldStatus = const _NotYielded();
        _stop();
        return;
      case _SessionTarget(:final gameId, :final canActivate):
        if (_yieldStatus case _YieldedFor(
          gameId: final yieldedId,
        ) when yieldedId != gameId) {
          _yieldStatus = const _NotYielded();
        }
        if (_session != null && _session!.gameId != gameId) {
          _stop();
        }
        if (ref.read(gameTunerProvider) is TuningRunning) {
          _stop();
          return;
        }
        if (_session != null) {
          _syncPauseState();
          return;
        }
        if (!canActivate || _isYieldedFor(gameId)) return;

        final profiles = ref.read(perfProfilesProvider).value;
        if (profiles != null) {
          final profile = profiles.effectiveFor(gameId);
          if (profile.autoTdpEnabled != true) {
            if (_isYieldedFor(gameId)) _yieldStatus = const _NotYielded();
            _stop();
            return;
          }
          _beginSession(gameId, profile);
          return;
        }

        // Profiles are still loading asynchronously; resolve them before starting.
        final session = _session = _Session(gameId);
        unawaited(_lookupAndStart(session));
    }
  }

  void _onApplierMutated() {
    if (!ref.mounted) return;
    final session = _session;
    if (session != null) {
      _syncPauseState();
      return;
    }
    // If Auto-TDP could not start earlier because EcoCap held TDP unavailable,
    // retry once EcoCap clears.
    final target = _target;
    if (target is! _SessionTarget ||
        !target.canActivate ||
        _isYieldedFor(target.gameId) ||
        ref.read(gameTunerProvider) is TuningRunning ||
        ref.read(perfProfileApplierProvider).isEcoCapActive) {
      return;
    }
    final profiles = ref.read(perfProfilesProvider).value;
    if (profiles == null) return;
    final profile = profiles.effectiveFor(target.gameId);
    if (profile.autoTdpEnabled == true) {
      _beginSession(target.gameId, profile);
    }
  }

  void _beginSession(String appId, GamePerfProfile profile) {
    final session = _session = _Session(appId);
    unawaited(_start(session, profile));
  }

  Future<void> _lookupAndStart(_Session session) async {
    PerfProfiles profiles;
    try {
      profiles = await ref.read(perfProfilesProvider.future);
    } on Object catch (e) {
      Log.perf.warning('auto-tdp "${session.gameId}": profiles read failed', e);
      if (ref.mounted && !_isEnded(session)) _stopSession(session);
      return;
    }
    if (!ref.mounted || _isEnded(session)) return;
    if (ref.read(gameTunerProvider) is TuningRunning) {
      _stopSession(session);
      return;
    }
    final profile = profiles.effectiveFor(session.gameId);
    if (profile.autoTdpEnabled != true) {
      _stopSession(session);
      return;
    }
    await _start(session, profile);
  }

  Future<void> _start(_Session session, GamePerfProfile profile) async {
    final applier = ref.read(perfProfileApplierProvider);
    final quick = ref.read(quickSettingsPortProvider);
    final delay = ref.read(quickDelayProvider);

    _SetupResult? setup;
    try {
      setup = await applier.serialize(() async {
        if (!ref.mounted || _isEnded(session)) return null;
        final displayFps = await _readDisplayFpsLimit(session.gameId);
        if (!ref.mounted || _isEnded(session)) return null;

        final ecoActive = applier.isEcoCapActive;
        final before = await quick.read();
        var tdp = before.tdp;
        if (!ecoActive &&
            tdp == null &&
            before.profiles.contains(customProfile)) {
          tdp = await enableCustomTdp(
            quick,
            delay,
            previousProfile: before.profile,
          );
        }
        if (tdp == null) return null;

        final minWatts =
            (profile.autoTdpMinWatts ?? GamePerfProfile.defaultAutoTdpMinWatts)
                .clamp(tdp.min, tdp.max);
        final maxWatts = (profile.tdpWatts ?? tdp.max).clamp(minWatts, tdp.max);

        var currentWatts = tdp.current;
        if (!ecoActive) {
          applier.markTouched(PerfField.performanceProfile);
          applier.markTouched(PerfField.tdpWatts);
          final clamped = currentWatts.clamp(minWatts, maxWatts);
          if (clamped != currentWatts) {
            await quick.setTdp(clamped);
            currentWatts = clamped;
          }
        }
        return _SetupResult(
          range: tdp.withCurrent(currentWatts),
          minWatts: minWatts,
          maxWatts: maxWatts,
          targetFps: _resolveTargetFps(profile, displayFps),
          initialWatts: currentWatts,
          profileFpsLimit: profile.fpsLimit,
        );
      });
    } on Object catch (e) {
      Log.perf.warning('auto-tdp "${session.gameId}": TDP setup failed', e);
      setup = null;
    }

    if (!ref.mounted || _isEnded(session)) return;
    if (ref.read(gameTunerProvider) is TuningRunning) {
      _stopSession(session);
      return;
    }
    if (setup == null) {
      Log.perf.info('auto-tdp "${session.gameId}": TDP unavailable');
      _stopSession(session);
      return;
    }

    final engine = AutoTdpEngine(
      minWatts: setup.minWatts,
      maxWatts: setup.maxWatts,
      targetFps: setup.targetFps,
      initialWatts: setup.initialWatts,
    );
    final pauseReason = _pauseReasonFor(session.gameId);
    final activity = pauseReason == null
        ? const _Monitoring()
        : _Paused(pauseReason);
    if (pauseReason != null) engine.resetSamples();

    final ready = _SessionReady(
      engine: engine,
      hardwareRange: setup.range,
      lastWrittenWatts: setup.initialWatts,
      profileFpsLimit: setup.profileFpsLimit,
      activity: activity,
    );
    session.phase = ready;
    _emitState(session.gameId, ready);

    session.subscription = ref
        .read(frameRatePortProvider)
        .watch()
        .listen(
          (fps) => _onFps(session, fps),
          onError: (Object e) {
            Log.perf.warning(
              'auto-tdp "${session.gameId}": frame rate stream error',
              e,
            );
            if (ref.mounted && !_isEnded(session)) _stopSession(session);
          },
          onDone: () {
            if (ref.mounted && !_isEnded(session)) {
              Log.perf.info(
                'auto-tdp "${session.gameId}": frame rate stream closed',
              );
              _stopSession(session);
            }
          },
        );
  }

  Future<void> _reconfigureSession(
    _Session session,
    GamePerfProfile profile,
  ) async {
    final applier = ref.read(perfProfileApplierProvider);
    final quick = ref.read(quickSettingsPortProvider);
    try {
      await applier.serialize(() async {
        if (!ref.mounted || _isEnded(session)) return;
        final phase = session.phase;
        if (phase is! _SessionReady) return;

        final displayFps = await _readDisplayFpsLimit(session.gameId);
        if (!ref.mounted || _isEnded(session)) return;
        final currentPhase = session.phase;
        if (currentPhase is! _SessionReady) return;

        final newTargetFps = _resolveTargetFps(profile, displayFps);
        final range = currentPhase.hardwareRange;
        final newMin =
            (profile.autoTdpMinWatts ?? GamePerfProfile.defaultAutoTdpMinWatts)
                .clamp(range.min, range.max);
        final newMax = (profile.tdpWatts ?? range.max).clamp(newMin, range.max);

        if (newTargetFps == currentPhase.engine.targetFps &&
            newMin == currentPhase.engine.minWatts &&
            newMax == currentPhase.engine.maxWatts &&
            profile.fpsLimit == currentPhase.profileFpsLimit) {
          return;
        }

        var watts = currentPhase.lastWrittenWatts;
        if (!applier.isEcoCapActive) {
          final clamped = watts.clamp(newMin, newMax);
          if (clamped != watts) {
            await quick.setTdp(clamped);
            watts = clamped;
          }
        }

        final newEngine = AutoTdpEngine(
          minWatts: newMin,
          maxWatts: newMax,
          targetFps: newTargetFps,
          initialWatts: watts,
        );
        final updated = currentPhase.copyWith(
          engine: newEngine,
          hardwareRange: range.withCurrent(watts),
          lastWrittenWatts: watts,
          profileFpsLimit: profile.fpsLimit,
        );
        session.phase = updated;
        _emitState(session.gameId, updated);
      });
    } on Object catch (e) {
      Log.perf.warning(
        'auto-tdp "${session.gameId}": live profile reconfigure failed',
        e,
      );
    }
  }

  Future<void> _resumeFromEco(_Session session) async {
    final applier = ref.read(perfProfileApplierProvider);
    final quick = ref.read(quickSettingsPortProvider);
    final delay = ref.read(quickDelayProvider);
    try {
      await applier.serialize(() async {
        if (!ref.mounted || _isEnded(session)) return;
        if (applier.isEcoCapActive) return;
        final phase = session.phase;
        if (phase is! _SessionReady) return;

        final before = await quick.read();
        var tdp = before.tdp;
        if (tdp == null && before.profiles.contains(customProfile)) {
          tdp = await enableCustomTdp(
            quick,
            delay,
            previousProfile: before.profile,
          );
        }
        if (!ref.mounted || _isEnded(session) || applier.isEcoCapActive) return;
        if (tdp == null) {
          _stopSession(session);
          return;
        }

        applier.markTouched(PerfField.performanceProfile);
        applier.markTouched(PerfField.tdpWatts);

        final currentPhase = session.phase;
        if (currentPhase is! _SessionReady) return;
        final minWatts = currentPhase.engine.minWatts.clamp(tdp.min, tdp.max);
        final maxWatts = currentPhase.engine.maxWatts.clamp(minWatts, tdp.max);
        final watts = tdp.current.clamp(minWatts, maxWatts);
        if (watts != tdp.current) {
          await quick.setTdp(watts);
        }

        final nextReason = _pauseReasonFor(session.gameId);
        final nextEngine = AutoTdpEngine(
          minWatts: minWatts,
          maxWatts: maxWatts,
          targetFps: currentPhase.engine.targetFps,
          initialWatts: watts,
        );
        final nextActivity = nextReason == null
            ? const _Monitoring()
            : _Paused(nextReason);
        final updated = currentPhase.copyWith(
          engine: nextEngine,
          hardwareRange: tdp.withCurrent(watts),
          lastWrittenWatts: watts,
          activity: nextActivity,
        );
        session.phase = updated;
        _emitState(session.gameId, updated);
      });
    } on Object catch (e) {
      Log.perf.warning(
        'auto-tdp "${session.gameId}": failed to resume after EcoCap',
        e,
      );
      if (ref.mounted && !_isEnded(session)) _stopSession(session);
    }
  }

  void _onFps(_Session session, double fps) {
    if (!ref.mounted || _isEnded(session)) return;
    final phase = session.phase;
    if (phase is! _SessionReady || phase.activity is! _Monitoring) return;
    if (ref.read(gameTunerProvider) is TuningRunning) {
      _stopSession(session);
      return;
    }

    final now = ref.read(autoTdpClockProvider)();
    final nextWatts = phase.engine.feed(fps, now: now);
    if (nextWatts == null) return;

    session.phase = phase.copyWith(activity: const _WritingTdp());
    unawaited(
      _applyWatts(
        session,
        phase.engine,
        nextWatts,
        expectedWatts: phase.lastWrittenWatts,
        wasRaise: nextWatts > phase.engine.currentWatts,
      ),
    );
  }

  Future<void> _applyWatts(
    _Session session,
    AutoTdpEngine engine,
    int nextWatts, {
    required int expectedWatts,
    required bool wasRaise,
  }) async {
    try {
      final quick = ref.read(quickSettingsPortProvider);
      final applier = ref.read(perfProfileApplierProvider);
      final outcome = await applier.serialize(() async {
        if (!ref.mounted || _isEnded(session)) return _WriteOutcome.aborted;
        if (applier.isEcoCapActive) return _WriteOutcome.pausedByEco;
        final current = (await quick.readTdp())?.current;
        if (current == null || current != expectedWatts) {
          return _WriteOutcome.overridden;
        }
        if (current != nextWatts) {
          await quick.setTdp(nextWatts);
        }
        return _WriteOutcome.written;
      });
      if (!ref.mounted || _isEnded(session)) return;
      final phase = session.phase;
      if (phase is! _SessionReady) return;

      switch (outcome) {
        case _WriteOutcome.aborted:
          return;
        case _WriteOutcome.pausedByEco:
          phase.engine.resetSamples();
          final updated = phase.copyWith(
            activity: const _Paused(_PauseReason.ecoCap),
          );
          session.phase = updated;
          _emitState(session.gameId, updated);
          return;
        case _WriteOutcome.overridden:
          Log.perf.info(
            'auto-tdp "${session.gameId}": yielded to manual TDP change',
          );
          _yieldStatus = _YieldedFor(session.gameId);
          _stopSession(session);
          return;
        case _WriteOutcome.written:
          final now = ref.read(autoTdpClockProvider)();
          engine.recordApplied(nextWatts, now: now, wasRaise: wasRaise);
          Log.perf.info(
            'auto-tdp "${session.gameId}": set TDP to $nextWatts W',
          );
          final pauseReason = _pauseReasonFor(session.gameId);
          if (pauseReason != null) phase.engine.resetSamples();
          final updated = phase.copyWith(
            hardwareRange: phase.hardwareRange.withCurrent(nextWatts),
            lastWrittenWatts: nextWatts,
            activity: pauseReason == null
                ? const _Monitoring()
                : _Paused(pauseReason),
          );
          session.phase = updated;
          _emitState(session.gameId, updated);
      }
    } on Object catch (e) {
      Log.perf.warning(
        'auto-tdp "${session.gameId}": failed to set TDP to $nextWatts W',
        e,
      );
      if (ref.mounted && !_isEnded(session)) {
        _stopSession(session);
      }
    }
  }

  Future<int?> _readDisplayFpsLimit(String gameId) async {
    try {
      return (await ref.read(displayPerfPortProvider).read()).fpsLimit;
    } on Object catch (e) {
      Log.perf.warning('auto-tdp "$gameId": display read failed', e);
      return null;
    }
  }

  int _resolveTargetFps(GamePerfProfile profile, int? displayFpsLimit) {
    final profileFps = profile.fpsLimit;
    if (profileFps != null && profileFps > 0) return profileFps;
    if (displayFpsLimit != null && displayFpsLimit > 0) return displayFpsLimit;
    return _defaultConfig.defaultTargetFps;
  }

  _PauseReason? _pauseReasonFor(String gameId) {
    if (ref.read(perfProfileApplierProvider).isEcoCapActive) {
      return _PauseReason.ecoCap;
    }
    final target = _target;
    if (target is! _SessionTarget ||
        target.gameId != gameId ||
        target.guideState != GuideSessionState.closed ||
        !target.onScreen) {
      return _PauseReason.overlayOrFocus;
    }
    if (ref.read(modalProvider) is QuickMenuState) {
      return _PauseReason.overlayOrFocus;
    }
    return null;
  }

  void _syncPauseState() {
    final session = _session;
    if (session == null) return;
    final phase = session.phase;
    if (phase is! _SessionReady) return;
    // Wait for any in-flight TDP write to finish; it re-checks pause state.
    if (phase.activity is _WritingTdp) return;

    final nextReason = _pauseReasonFor(session.gameId);
    switch ((phase.activity, nextReason)) {
      case (_Monitoring(), null):
        return;
      case (_Paused(:final reason), final next?) when reason == next:
        return;
      case (_Paused(reason: _PauseReason.ecoCap), null):
        // Resuming from EcoCap: re-read hardware TDP and sync before resuming.
        session.phase = phase.copyWith(activity: const _WritingTdp());
        unawaited(_resumeFromEco(session));
        return;
      case (_, final reason?):
        phase.engine.resetSamples();
        final updated = phase.copyWith(activity: _Paused(reason));
        session.phase = updated;
        _emitState(session.gameId, updated);
      case (_, null):
        phase.engine.resetSamples();
        final updated = phase.copyWith(activity: const _Monitoring());
        session.phase = updated;
        _emitState(session.gameId, updated);
    }
  }

  void _emitState(String gameId, _SessionReady ready) {
    state = switch (ready.activity) {
      _Paused() => AutoTdpPaused(
        gameId: gameId,
        lastWatts: ready.lastWrittenWatts,
        targetFps: ready.engine.targetFps,
      ),
      _Monitoring() || _WritingTdp() => AutoTdpActive(
        gameId: gameId,
        currentWatts: ready.engine.currentWatts,
        targetFps: ready.engine.targetFps,
        minWatts: ready.engine.minWatts,
        maxWatts: ready.engine.maxWatts,
      ),
    };
  }

  bool _isYieldedFor(String gameId) => switch (_yieldStatus) {
    _YieldedFor(gameId: final id) => id == gameId,
    _NotYielded() => false,
  };

  bool _isEnded(_Session session) =>
      !identical(_session, session) || session.phase is _SessionEnded;

  void _stopSession(_Session session) {
    session.dispose();
    if (!identical(_session, session)) return;
    _session = null;
    if (ref.mounted && state is! AutoTdpIdle) {
      state = const AutoTdpIdle();
    }
  }

  void _stop() {
    final session = _session;
    if (session != null) {
      _stopSession(session);
    } else if (ref.mounted && state is! AutoTdpIdle) {
      state = const AutoTdpIdle();
    }
  }

  void _disposeSession() {
    _session?.dispose();
    _session = null;
  }
}

sealed class _ObservedTarget {
  const _ObservedTarget();
}

final class _NoTarget extends _ObservedTarget {
  const _NoTarget();
}

final class _SessionTarget extends _ObservedTarget {
  const _SessionTarget({
    required this.gameId,
    required this.guideState,
    required this.onScreen,
    required this.canActivate,
  });

  final String gameId;
  final GuideSessionState guideState;
  final bool onScreen;
  final bool canActivate;
}

sealed class _YieldStatus {
  const _YieldStatus();
}

final class _NotYielded extends _YieldStatus {
  const _NotYielded();
}

final class _YieldedFor extends _YieldStatus {
  const _YieldedFor(this.gameId);

  final String gameId;
}

sealed class _SessionPhase {
  const _SessionPhase();
}

final class _SessionStarting extends _SessionPhase {
  const _SessionStarting();
}

final class _SessionReady extends _SessionPhase {
  const _SessionReady({
    required this.engine,
    required this.hardwareRange,
    required this.lastWrittenWatts,
    required this.profileFpsLimit,
    required this.activity,
  });

  final AutoTdpEngine engine;
  final TdpRange hardwareRange;
  final int lastWrittenWatts;
  final int? profileFpsLimit;
  final _SessionActivity activity;

  _SessionReady copyWith({
    AutoTdpEngine? engine,
    TdpRange? hardwareRange,
    int? lastWrittenWatts,
    int? profileFpsLimit,
    _SessionActivity? activity,
  }) => _SessionReady(
    engine: engine ?? this.engine,
    hardwareRange: hardwareRange ?? this.hardwareRange,
    lastWrittenWatts: lastWrittenWatts ?? this.lastWrittenWatts,
    profileFpsLimit: profileFpsLimit ?? this.profileFpsLimit,
    activity: activity ?? this.activity,
  );
}

final class _SessionEnded extends _SessionPhase {
  const _SessionEnded();
}

sealed class _SessionActivity {
  const _SessionActivity();
}

final class _Monitoring extends _SessionActivity {
  const _Monitoring();
}

final class _WritingTdp extends _SessionActivity {
  const _WritingTdp();
}

final class _Paused extends _SessionActivity {
  const _Paused(this.reason);

  final _PauseReason reason;
}

enum _PauseReason { overlayOrFocus, ecoCap }

enum _WriteOutcome { aborted, pausedByEco, overridden, written }

final class _SetupResult {
  const _SetupResult({
    required this.range,
    required this.minWatts,
    required this.maxWatts,
    required this.targetFps,
    required this.initialWatts,
    required this.profileFpsLimit,
  });

  final TdpRange range;
  final int minWatts;
  final int maxWatts;
  final int targetFps;
  final int initialWatts;
  final int? profileFpsLimit;
}

class _Session {
  _Session(this.gameId);

  final String gameId;
  _SessionPhase phase = const _SessionStarting();
  StreamSubscription<double>? subscription;

  void dispose() {
    phase = const _SessionEnded();
    unawaited(subscription?.cancel());
    subscription = null;
  }
}
