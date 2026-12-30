// Layer 4 — AppController: the lifecycle source of truth (§6).
//
// Orchestrates the whole "launch → correlate window → run → pause/resume →
// close" flow through the lifecycle ports: it knows no compositor, signal or
// file. The UI and the input layer talk only to this controller. Enforces "one
// active application at a time" (§6.10).

import 'dart:async';

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/display_waker.dart';
import 'package:switch_launcher/src/lifecycle/guide_input_coordinator.dart';
import 'package:switch_launcher/src/lifecycle/launch_pipeline.dart';
import 'package:switch_launcher/src/lifecycle/launch_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_events.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/overlay_coordinator.dart';
import 'package:switch_launcher/src/lifecycle/pause_controller.dart';
import 'package:switch_launcher/src/lifecycle/paused_session_recovery.dart';
import 'package:switch_launcher/src/lifecycle/session_cleanup.dart';
import 'package:switch_launcher/src/lifecycle/window_tracker.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

export 'package:switch_launcher/src/lifecycle/lifecycle_events.dart'
    show ControllerSignal;

class AppController implements LifecycleControllerPort {
  AppController({
    required CompositorPort compositor,
    required LifecycleOptions options,
    required ProcessPort process,
    required PausedSessionStore pausedStore,
    InputIsolationService? inputIsolation,
    GuideWindowPort? guideWindow,
  }) : _compositor = compositor,
       _options = options,
       _process = process,
       _pausedStore = pausedStore,
       _guideWindow = guideWindow {
    _guide = GuideInputCoordinator(
      service: inputIsolation,
      timeout: () => _options.isolationTimeout,
      onReleaseError: (detail) =>
          _reportError(LifecycleErrorKind.inputStuck, detail),
    );
    _windows = WindowTracker(
      compositor: compositor,
      process: process,
      // Polled: a toast per attempt would only repeat what the launch says.
      onError: Log.lifecycle.warning,
      activeSession: () => _active,
      onDisplayFailed: (inst, error) =>
          _reportError(LifecycleErrorKind.displayFailed, error, inst),
    );
    _pipeline = LaunchPipeline(
      compositor: compositor,
      process: process,
      windows: _windows,
      options: () => _options,
    );
    _cleanup = SessionCleanup(
      compositor: compositor,
      process: process,
      pausedStore: pausedStore,
      guideWindow: guideWindow,
      input: _guide,
      closeTimeout: () => _options.closeTimeout,
      onReport: _reportError,
    );
    _pauser = PauseController(
      compositor: compositor,
      process: process,
      pausedStore: pausedStore,
      emit: _emitAndSettleExit,
      isActive: (inst) => identical(_active, inst),
    );
    _overlay = OverlayCoordinator(
      host: _ControllerOverlayHost(this),
      compositor: compositor,
      process: process,
      guideWindow: guideWindow,
      input: _guide,
      pauser: _pauser,
      launch: _launch,
      events: _events,
      onReport: _reportError,
    );
  }

  final CompositorPort _compositor;
  LifecycleOptions _options;
  final ProcessPort _process;
  final PausedSessionStore _pausedStore;
  late final GuideInputCoordinator _guide;
  late final WindowTracker _windows;
  late final SessionCleanup _cleanup;
  late final PauseController _pauser;
  late final LaunchPipeline _pipeline;
  late final OverlayCoordinator _overlay;
  final GuideWindowPort? _guideWindow;

  AppInstance? _active;
  @override
  AppInstance? get active => _active;

  @override
  GuideSessionState get guideState => _overlay.guideState;
  @override
  bool get guideIsOpen => _overlay.guideIsOpen;
  @override
  bool get guideSessionActive => _overlay.guideSessionActive;
  @override
  bool get quickMenuOpen => _overlay.quickMenuOpen;
  @override
  bool get inputIsolationHeld => _guide.held;
  @override
  bool get hasActive => _active != null;
  @override
  LifecycleState get state => _active?.state ?? LifecycleState.stopped;

  final _launch = LaunchState();

  /// A launch waiting for its process (Steam client starting).
  @override
  bool get hasPendingLaunch => _active == null && _launch.pending != null;

  /// Gives up a launch still waiting for its process; no-op otherwise.
  /// The process port notices at its next poll.
  @override
  void cancelPendingLaunch() {
    if (hasPendingLaunch) _launch.cancel();
  }

  bool _veiledOver(AppInstance inst) {
    final showing =
        inst.state == LifecycleState.starting ||
        inst.state == LifecycleState.running;
    // Pure: the veil is cleared explicitly when the Guide or quick menu opens
    // (it never returns once the player is back at the launcher).
    return _launch.veil &&
        showing &&
        guideState == GuideSessionState.closed &&
        !quickMenuOpen;
  }

  @override
  LifecycleSnapshot get snapshot {
    final inst = _active;
    if (inst != null) {
      return FollowedSession(
        state: inst.state,
        applicationId: inst.id,
        title: inst.entry.title,
        guideState: guideState,
        launching: _veiledOver(inst),
        applicationInFront: inst.inFront && inst.state.isActive,
      );
    }
    return switch (_launch.pending) {
      final entry? => PendingLaunch(
        applicationId: entry.id,
        title: entry.title,
      ),
      null => const NoSession(),
    };
  }

  final _events = LifecycleEvents();
  bool _disposed = false;

  @override
  Stream<LifecycleState> get onState => _events.states;
  @override
  Stream<ControllerSignal> get onSignal => _events.signals;
  @override
  Stream<LifecycleError> get onError => _events.errors;

  /// Met à jour uniquement les paramètres nécessaires au cycle de vie.
  @override
  void updateOptions(LifecycleOptions next) {
    _options = next;
  }

  // --- Launch (§6.5) -------------------------------------------------------

  void _reportError(
    LifecycleErrorKind kind,
    Object detail, [
    AppInstance? inst,
    String? title,
  ]) {
    _events.error(kind, detail, title: title ?? inst?.entry.title ?? '');
  }

  @override
  Future<void> launch(CatalogApplication entry) async {
    if (_active != null || _launch.reserved || _guide.busy) {
      Log.lifecycle.warning(
        'launch "${entry.id}" ignored: active=${_active?.id} '
        'reserved=${_launch.reserved} guideBusy=${_guide.busy}',
      );
      // A second A while starting is not worth a message.
      if (_active != null && !_launch.reserved) {
        _reportError(
          LifecycleErrorKind.alreadyRunning,
          'launch "${entry.id}" refused',
        );
      }
      return;
    }
    // Réserver avant le premier await : deux pressions A ne peuvent pas
    // créer deux sessions concurrentes.
    _launch.begin(entry);
    _events.state(LifecycleState.stopped);
    _events.signal(ControllerSignal.launching);

    try {
      final outcome = await _pipeline.run(
        entry,
        isCancelled: () => _disposed || _launch.cancelled,
        isDisposed: () => _disposed,
        onFollowed: _follow,
        isStarting: _isStarting,
      );
      // The session may have changed since the pipeline returned: check it
      // again before acting on the outcome.
      switch (outcome) {
        case LaunchCancelled():
          _clearPending();
          if (!_disposed) _events.signal(ControllerSignal.home);
        case LaunchNotStarted(:final kind, :final detail):
          _clearPending();
          _reportError(kind, detail, null, entry.title);
          _events.signal(ControllerSignal.home);
        case LaunchPresented(:final inst):
          if (!_isStarting(inst)) return await _returnAfterAbandonedStart();
          _emitAndSettleExit(inst, LifecycleState.running);
          _setForeground(true);
        case LaunchStartFailed(
          :final inst,
          :final kind,
          :final reason,
          :final presentationAttempted,
        ):
          if (_isStarting(inst)) {
            await _failStartup(inst, kind, reason);
          } else if (presentationAttempted) {
            await _returnAfterAbandonedStart();
          }
        case LaunchAbandoned(:final presentationAttempted):
          if (presentationAttempted) await _returnAfterAbandonedStart();
      }
    } finally {
      _launch.release();
    }
  }

  void _follow(AppInstance inst) {
    _active = inst;
    _launch.followed();
    _emit(inst, LifecycleState.starting);
    _watchExit(inst);
  }

  // False once closed, even while the close is still terminating the group.
  bool _isStarting(AppInstance inst) =>
      identical(_active, inst) && inst.state == LifecycleState.starting;

  /// A presentation that outlived its session may have left the launcher.
  Future<void> _returnAfterAbandonedStart() async {
    if (_disposed) return;
    try {
      await _returnToLauncher();
    } catch (error) {
      _reportError(LifecycleErrorKind.homeUnavailable, error);
    }
  }

  Future<void> _failStartup(
    AppInstance inst,
    LifecycleErrorKind kind,
    String reason,
  ) async {
    // A close or a newer session already owns the registry. Late startup
    // results must never transition that session or publish stale errors.
    if (!identical(_active, inst)) return;
    Log.lifecycle.warning('startup of "${inst.id}" failed: $reason');
    // Clear overlay state before emitting terminal states so snapshots
    // never carry a stale guideState.
    _overlay.reset();
    _emit(inst, LifecycleState.failed);
    _reportError(kind, reason, inst);
    await _endSession(
      inst,
      _cleanup.abortStartup,
      signal: ControllerSignal.error,
    );
  }

  void _clearPending() {
    _launch.abandon();
    // A launch cancelled by dispose() unwinds after the streams are closed.
    if (!_disposed) _events.state(LifecycleState.stopped);
  }

  // --- Guide button dispatch (§6.11, §6.12) --------------------------------

  @override
  Future<void> handleGuide() async {
    final inst = _active;
    if (inst == null || inst.state.isTransitioning) {
      Log.guide.info(
        'Guide pressed, ignored (active=${inst?.id}, state=${inst?.state.name})',
      );
      return;
    }
    Log.guide.info(
      'Guide pressed: "${inst.id}" state=${inst.state.name} '
      'action=${inst.entry.launchSpec.guideAction.name} guide=${guideState.name}',
    );

    // Guide pressed over the quick menu: from here the Guide path owns the
    // window and the input the quick menu held. A close keeps the menu open, so
    // that closeActive() knows there is a window to hide.
    switch (inst.entry.launchSpec.guideAction) {
      case GuideAction.pauseMenu:
      case GuideAction.openMenu:
        _overlay.handOver();
        await openGuideMenu();
      case GuideAction.background:
        // Keep the old action's meaning: return to the launcher without
        // opening UI. A live realtime client is still isolated from it.
        _overlay.handOver();
        await retainSessionAtLauncher();
      case GuideAction.disconnect:
      case GuideAction.close:
        // Both historical actions terminate the local client process. The
        // launcher has no protocol proving that a remote game was closed.
        await closeActive();
    }
  }

  // The Guide and quick menu operations are documented on [OverlayCoordinator].

  @override
  Future<void> openGuideMenu() => _overlay.openGuideMenu();

  @override
  Future<void> retainSessionAtLauncher() => _overlay.retainSessionAtLauncher();

  // --- Quick menu (no pause) -----------------------------------------------

  @override
  Future<bool> openQuickMenu() => _overlay.openQuickMenu();

  @override
  Future<void> closeQuickMenu() => _overlay.closeQuickMenu();

  // --- Pause / resume (§6.8) ----------------------------------------------

  @override
  Future<void> pause() async {
    final inst = _active;
    if (inst == null || inst.state != LifecycleState.running) return;
    if (!inst.isPausable) return;

    if (!await _pause(inst, context: 'pause')) return;
    _events.signal(ControllerSignal.pausedOverlay);
  }

  @override
  Future<void> resume() => returnToSession();

  @override
  Future<void> returnToSession() => _overlay.returnToSession();

  // --- Close (§6.9) --------------------------------------------------------

  @override
  Future<bool> closeActive() async {
    // Runs after an in-flight Guide operation instead of dropping the request.
    await _guide.waitIdle();
    // Cancel any quick menu opening still in flight so it cleans up its grab
    // and window instead of opening after closeActive checks quickMenuOpen.
    // Do not block on it: a gated acquire/show may finish after teardown.
    _guide.cancelQuickMenuOpening();
    final inst = _active;
    bool closable() =>
        identical(_active, inst) &&
        (inst?.state == LifecycleState.starting ||
            inst?.state == LifecycleState.running ||
            inst?.state == LifecycleState.paused);
    if (inst == null) return true;
    if (!closable()) return false;

    // Never tear down a healthy process because the presentation failed. A
    // close requested from the menu must first make the menu non-visible.
    if (guideSessionActive || quickMenuOpen) {
      try {
        await _guideWindow?.hide();
      } catch (error) {
        _reportError(LifecycleErrorKind.closeFailed, error, inst);
        return false;
      }
      _overlay.noteWindowHidden();
      // Another close or a natural exit may have run meanwhile.
      if (!closable()) return false;
    }

    if (inst.state == LifecycleState.paused) {
      bool continued;
      try {
        continued = _process.resume(inst.scope);
      } catch (error) {
        await _failActive(
          inst,
          LifecycleErrorKind.closeFailed,
          'could not resume process group for close: $error',
          resumeBeforeTerminate: false,
        );
        return false;
      }
      if (!continued) {
        await _failActive(
          inst,
          LifecycleErrorKind.closeFailed,
          'could not resume process group for close',
          resumeBeforeTerminate: false,
        );
        return false;
      }
    }
    Log.lifecycle.info('closing "${inst.id}" on request');
    _emit(inst, LifecycleState.stopping);
    final failure = await _cleanup.closeActive(inst);
    if (failure != null) {
      Log.lifecycle.severe('"${inst.id}" failed: $failure');
      _reportError(LifecycleErrorKind.closeFailed, failure, inst);
      // Clear overlay state before emitting terminal states so snapshots
      // never carry a stale guideState.
      _overlay.reset();
      if (inst.state.canTransitionTo(LifecycleState.failed)) {
        _emit(inst, LifecycleState.failed);
      }
      if (inst.state.canTransitionTo(LifecycleState.stopped)) {
        _emit(inst, LifecycleState.stopped);
      }
      _finalize(inst);
      Log.lifecycle.info('teardown "${inst.id}" done');
      _events.signal(ControllerSignal.error);
      return false;
    }
    _overlay.reset();
    if (inst.state.canTransitionTo(LifecycleState.stopped)) {
      _emit(inst, LifecycleState.stopped);
    }
    _finalize(inst);
    Log.lifecycle.info('"${inst.id}" closed');
    _events.signal(ControllerSignal.home);
    return true;
  }

  // --- Natural termination / crash watching (§6.9) -------------------------

  /// Session whose group disappeared during a transition.
  AppInstance? _exitDeferred;

  void _watchExit(AppInstance inst) {
    inst.process.exitCode.then<void>(
      (_) => _handleNaturalExit(inst),
      onError: (Object error, StackTrace stackTrace) =>
          _handleProcessExitError(inst, error, stackTrace),
    );
  }

  Future<void> _handleNaturalExit(AppInstance inst) async {
    try {
      if (_disposed) return;
      // Le leader peut disparaître avant ses descendants : on conserve le
      // suivi jusqu'à disparition réelle du groupe, sans timeout arbitraire.
      await _process.exited(inst.scope);

      if (_disposed || _active != inst) return;
      // Nobody will look again: remember it until the state settles.
      if (inst.state.isTransitioning) {
        _exitDeferred = inst;
        return;
      }
      if (inst.state != LifecycleState.running &&
          inst.state != LifecycleState.paused) {
        return;
      }

      Log.lifecycle.info(
        '"${inst.id}" exited by itself (pid=${inst.pid}, was ${inst.state.name})',
      );
      _emit(inst, LifecycleState.stopped);
      await _endSession(
        inst,
        _cleanup.onNaturalExit,
        signal: ControllerSignal.home,
      );
    } catch (error, stackTrace) {
      _handleProcessExitError(inst, error, stackTrace);
    }
  }

  void _handleProcessExitError(
    AppInstance inst,
    Object error,
    StackTrace stackTrace,
  ) {
    if (_disposed || !identical(_active, inst)) return;
    Log.lifecycle.severe(
      'exit observer failed for pid ${inst.pid}',
      error,
      stackTrace,
    );
    _reportError(
      LifecycleErrorKind.followFailed,
      'could not observe process ${inst.pid}: $error',
      inst,
    );
    // A failed exit future is not proof that descendants stopped. Keep the
    // same group-based policy and let the normal watcher resolve it.
    if (!_process.isAlive(inst.scope) && inst.state.isActive) {
      // Reuse the complete natural-exit cleanup. Finalizing directly here
      // would leave a visible Guide layer, a paused-session record or an
      // EVIOCGRAB held after an exit-observer error.
      unawaited(_handleNaturalExit(inst));
    }
  }

  /// Tells a backend that tunes its interception (InputPlumber) whether an
  /// application owns the screen. Backends without the notion ignore it.
  void _setForeground(bool foreground) {
    final Object? service = _guide.service;
    if (service is InputForegroundAware) {
      unawaited(
        service
            .setApplicationForeground(foreground: foreground)
            .catchError(
              (Object error) => Log.input.fine(
                'could not update application foreground ($foreground): $error',
              ),
            ),
      );
    }
  }

  // --- Display wake on controller activity (§8, Annexe A) ------------------

  late final _waker = DisplayWaker(_compositor);

  @override
  Future<void> wakeDisplay() => _waker.wake();

  // --- Startup ---------------------------------------------------------------

  /// Puts the launcher on screen at startup. Under Sway the configuration
  /// already places it on its workspace; gamescope shows nothing until a
  /// client asks, so the launcher must present itself. Its window may not be
  /// mapped yet when the compositor connects: retry until [timeout]. A session
  /// resumed by [recoverOrphans] keeps the screen.
  @override
  Future<void> presentLauncher({
    Duration timeout = const Duration(seconds: 15),
    Duration retryEvery = const Duration(milliseconds: 250),
  }) async {
    final elapsed = Stopwatch()..start();
    while (!_disposed && _active == null) {
      try {
        await _returnToLauncher();
        Log.lifecycle.info(
          'launcher presented at startup (${elapsed.elapsedMilliseconds} ms)',
        );
        return;
      } on CompositorException catch (error) {
        if (_disposed) return;
        if (elapsed.elapsed >= timeout) {
          _reportError(LifecycleErrorKind.homeUnavailable, error);
          return;
        }
        await Future<void>.delayed(retryEvery);
      }
    }
  }

  // --- Crash recovery (§6.13) ---------------------------------------------

  /// Unfreezes an application left paused by a launcher that crashed, and
  /// cleans up any leftover orphan game scopes from a previous launcher run.
  @override
  Future<void> recoverOrphans() async {
    final recovery = PausedSessionRecovery(
      store: _pausedStore,
      process: _process,
      onReport: _reportError,
    );
    final recovered = await recovery.run();
    final cleaned = await _process.cleanupOrphanScopes();
    if (!recovered && cleaned == 0) return;
    try {
      await _returnToLauncher();
    } catch (e) {
      _reportError(LifecycleErrorKind.homeUnavailable, e);
    }
  }

  // --- Shared with the overlay ---------------------------------------------

  Future<bool> _releaseInputIsolation() => _guide.release();

  /// False when the pause failed: the session is then already torn down.
  Future<bool> _pause(
    AppInstance inst, {
    required String context,
    bool keepOnScreen = false,
  }) async {
    switch (await _pauser.pause(
      inst,
      context: context,
      keepOnScreen: keepOnScreen,
    )) {
      case PauseSucceeded():
        return true;
      case PauseFailed(:final kind, :final reason):
        await _failActive(inst, kind, reason);
        return false;
    }
  }

  // --- Helpers -------------------------------------------------------------

  Future<void> _returnToLauncher() => _compositor.showLauncher();

  Future<void> _failActive(
    AppInstance inst,
    LifecycleErrorKind kind,
    String reason, {
    bool? resumeBeforeTerminate,
  }) async {
    final shouldResume =
        resumeBeforeTerminate ?? inst.state == LifecycleState.paused;
    Log.lifecycle.severe('"${inst.id}" failed: $reason');
    _reportError(kind, reason, inst);
    // Clear overlay state before emitting terminal states so snapshots
    // never carry a stale guideState.
    _overlay.reset();
    if (inst.state.canTransitionTo(LifecycleState.failed)) {
      _emit(inst, LifecycleState.failed);
    }
    await _endSession(
      inst,
      (inst) => _cleanup.failActive(inst, resumeBeforeTerminate: shouldResume),
      signal: ControllerSignal.error,
      markStopped: true,
    );
  }

  /// Common tail of every [SessionCleanup] scenario: [_active] is always reset
  /// by [_finalize], then [signal] published.
  Future<void> _endSession(
    AppInstance inst,
    Future<void> Function(AppInstance inst) cleanUp, {
    required ControllerSignal signal,
    bool markStopped = false,
  }) async {
    await cleanUp(inst);
    if (markStopped && inst.state.canTransitionTo(LifecycleState.stopped)) {
      _emit(inst, LifecycleState.stopped);
    }
    _finalize(inst);
    Log.lifecycle.info('teardown "${inst.id}" done');
    _events.signal(signal);
  }

  /// Records a state transition, logs it and publishes it.
  void _emit(AppInstance inst, LifecycleState to) {
    final from = inst.state;
    inst.transitionTo(to);
    Log.lifecycle.info(
      '"${inst.id}" ${from.name} -> ${to.name} (pid=${inst.pid})',
    );
    _events.state(inst.state);
  }

  /// Emits a transition and schedules any natural exit that was deferred while
  /// the session was in `starting`, `pausing` or `resuming`.
  void _emitAndSettleExit(AppInstance inst, LifecycleState to) {
    _emit(inst, to);
    if (identical(_exitDeferred, inst) &&
        (to == LifecycleState.running || to == LifecycleState.paused)) {
      _exitDeferred = null;
      // After the Guide operation, so that it cannot show over the teardown.
      unawaited(
        _guide.runAfterCurrent(() => _handleNaturalExit(inst), track: false),
      );
    }
  }

  void _finalize(AppInstance inst) {
    if (identical(_active, inst)) {
      _active = null;
      _exitDeferred = null;
      _launch.dropVeil();
      _setForeground(false);
      _overlay.reset();
    }
  }

  @override
  Future<void> dispose() async {
    Log.lifecycle.info('controller dispose (active=${_active?.id})');
    _disposed = true;
    await _guide.drainAll();
    await _windows.dispose();
    try {
      await _guideWindow?.hide();
    } catch (error) {
      Log.lifecycle.warning('could not hide Guide menu on dispose: $error');
    }
    if (_guide.held) {
      try {
        await _releaseInputIsolation();
      } catch (error) {
        Log.lifecycle.warning('could not release input on dispose: $error');
      }
    }
    await _compositor.close();
    await _events.close();
  }
}

/// Gives [OverlayCoordinator] the session without widening the public API.
class _ControllerOverlayHost implements OverlayHost {
  const _ControllerOverlayHost(this._controller);

  final AppController _controller;

  @override
  AppInstance? get activeSession => _controller._active;

  @override
  bool get isDisposed => _controller._disposed;

  // Both hand back the controller's own future: no extra turn is added.
  @override
  Future<bool> pause(
    AppInstance inst, {
    required String context,
    required bool keepOnScreen,
  }) => _controller._pause(inst, context: context, keepOnScreen: keepOnScreen);

  @override
  Future<void> fail(AppInstance inst, LifecycleErrorKind kind, String reason) =>
      _controller._failActive(inst, kind, reason);
}
