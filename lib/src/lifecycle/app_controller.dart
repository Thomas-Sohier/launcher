// Layer 4 — AppController: the lifecycle source of truth (§6).
//
// Orchestrates the whole "launch → correlate window → run → pause/resume →
// close" flow through the lifecycle ports: it knows no compositor, signal or
// file. The UI and the input layer talk only to this controller. Enforces "one
// active application at a time" (§6.10).

import 'dart:async';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/display_waker.dart';
import 'package:switch_launcher/src/lifecycle/guide_input_coordinator.dart';
import 'package:switch_launcher/src/lifecycle/launch_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_events.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/paused_session_recovery.dart';
import 'package:switch_launcher/src/lifecycle/session_cleanup.dart';
import 'package:switch_launcher/src/lifecycle/window_tracker.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

export 'package:switch_launcher/src/lifecycle/lifecycle_events.dart'
    show ControllerSignal;

class AppController {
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
    _windowSub = _compositor.onWindow.listen(_onWindowEvent);
  }

  final CompositorPort _compositor;
  LifecycleOptions _options;
  final ProcessPort _process;
  final PausedSessionStore _pausedStore;
  late final GuideInputCoordinator _guide;
  late final WindowTracker _windows;
  late final SessionCleanup _cleanup;
  final GuideWindowPort? _guideWindow;

  StreamSubscription<CompositorWindowEvent>? _windowSub;

  AppInstance? _active;
  AppInstance? get active => _active;

  GuideSessionState _guideState = GuideSessionState.closed;

  GuideSessionState get guideState => _guideState;
  bool get guideIsOpen => _guideState == GuideSessionState.open;
  bool get guideSessionActive =>
      _guideState == GuideSessionState.open ||
      _guideState == GuideSessionState.retained;
  bool get inputIsolationHeld => _guide.held;
  bool get hasActive => _active != null;
  LifecycleState get state => _active?.state ?? LifecycleState.stopped;

  final _launch = LaunchState();

  /// A launch waiting for its process (Steam client starting).
  bool get hasPendingLaunch => _active == null && _launch.pending != null;

  /// Gives up a launch still waiting for its process; no-op otherwise.
  /// The process port notices at its next poll.
  void cancelPendingLaunch() {
    if (hasPendingLaunch) _launch.cancel();
  }

  bool get _veiled {
    final inst = _active;
    if (inst == null) return _launch.pending != null;
    final showing =
        inst.state == LifecycleState.starting ||
        inst.state == LifecycleState.running;
    // Pure: the veil is cleared explicitly when the Guide or quick menu opens
    // (it never returns once the player is back at the launcher).
    return _launch.veil &&
        showing &&
        _guideState == GuideSessionState.closed &&
        !_quickMenuOpen;
  }

  LifecycleSnapshot get snapshot {
    final instance = _active;
    final pending = _launch.pending;
    if (instance == null && pending != null) {
      return LifecycleSnapshot(
        state: LifecycleState.stopped,
        applicationId: pending.id,
        title: pending.title,
        launching: true,
      );
    }
    return instance == null
        ? const LifecycleSnapshot(
            state: LifecycleState.stopped,
            applicationId: '',
            title: '',
          )
        : LifecycleSnapshot(
            launching: _veiled,
            state: instance.state,
            applicationId: instance.id,
            title: instance.entry.title,
            guideState: _guideState,
            inputIsolationState:
                _guide.service?.isolationState ?? InputIsolationState.released,
            inputIsolationGeneration: _guide.generation,
          );
  }

  final _events = LifecycleEvents();
  bool _disposed = false;

  Stream<LifecycleState> get onState => _events.states;
  Stream<ControllerSignal> get onSignal => _events.signals;
  Stream<LifecycleError> get onError => _events.errors;

  /// Met à jour uniquement les paramètres nécessaires au cycle de vie.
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
    final launching = Stopwatch()..start();
    Log.lifecycle.info(
      'launch "${entry.id}" (${entry.title}), profile=${entry.launchSpec.profile.name} '
      'fullscreen=${entry.launchSpec.fullscreen} steam=${entry.launchSpec.steamAppId}',
    );
    _events.state(LifecycleState.stopped);
    _events.signal(ControllerSignal.launching);

    late AppInstance inst;
    try {
      inst = AppInstance(
        entry: entry,
        launch: await _process.launch(
          entry,
          isCancelled: () => _disposed || _launch.cancelled,
        ),
      );
    } on ProcessLaunchCancelledException {
      Log.lifecycle.info(
        'launch "${entry.id}" cancelled before the process was followed',
      );
      _launch.release();
      _clearPending();
      if (!_disposed) _events.signal(ControllerSignal.home);
      return;
    } on ProcessLaunchException catch (e) {
      _launch.release();
      _clearPending();
      _reportError(
        switch (e.reason) {
          ProcessLaunchFailure.steamElsewhere =>
            LifecycleErrorKind.steamElsewhere,
          ProcessLaunchFailure.steamNotStarted =>
            LifecycleErrorKind.steamNotStarted,
        },
        e,
        null,
        entry.title,
      );
      _events.signal(ControllerSignal.home);
      return;
    } catch (e, st) {
      Log.lifecycle.severe('launch "${entry.id}": spawn failed', e, st);
      _launch.release();
      _clearPending();
      _reportError(LifecycleErrorKind.launchFailed, e, null, entry.title);
      _events.signal(ControllerSignal.home);
      return;
    }

    _active = inst;
    _launch.followed();
    Log.lifecycle.info(
      'process followed: pid=${inst.pid} ${inst.scope} '
      '(${launching.elapsedMilliseconds} ms since launch)',
    );
    _emit(inst, LifecycleState.starting);
    _watchExit(inst);

    // False once closed, even while the close is still terminating the group.
    bool starting() =>
        identical(_active, inst) && inst.state == LifecycleState.starting;

    try {
      final window = await _windows.waitFor(
        inst,
        timeout: inst.scope.isTree
            ? _options.steamWindowTimeout
            : _options.launchTimeout,
        isCancelled: () => _disposed || !starting(),
      );
      // closeActive() may have run while the compositor was being polled.
      if (!starting()) return;
      if (window == null) {
        Log.lifecycle.warning(
          'no window for pid=${inst.pid} ${inst.scope} after '
          '${launching.elapsedMilliseconds} ms (alive=${_process.isAlive(inst.scope)})',
        );
        await _failStartup(
          inst,
          LifecycleErrorKind.noWindow,
          'no window appeared within timeout',
        );
        return;
      }
      Log.lifecycle.info(
        'window found: id=${window.id} app_id=${window.appId} '
        'class=${window.windowClass} pid=${window.pid} '
        '(${launching.elapsedMilliseconds} ms since launch)',
      );

      inst.attachWindow(window);

      await _compositor.presentApplication(
        window.id,
        fullscreen: entry.launchSpec.fullscreen,
      );
      if (!starting()) return await _returnAfterAbandonedStart();

      Log.lifecycle.info(
        'presented "${inst.id}" (${launching.elapsedMilliseconds} ms since launch)',
      );
      _emit(inst, LifecycleState.running);
      _setForeground(true);
    } catch (e, st) {
      Log.lifecycle.severe('launch "${entry.id}": setup failed', e, st);
      if (!starting()) return await _returnAfterAbandonedStart();
      await _failStartup(
        inst,
        LifecycleErrorKind.launchFailed,
        'lifecycle setup failed: $e',
      );
    } finally {
      _launch.release();
    }
  }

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
    _emit(inst, LifecycleState.failed);
    _reportError(kind, reason, inst);
    await _teardown(
      inst,
      terminate: true,
      clearPersisted: false,
      hideGuide: false,
      releaseIsolation: false,
      signal: ControllerSignal.error,
      terminateLabel: 'Could not terminate failed launch',
    );
  }

  void _clearPending() {
    _launch.abandon();
    // A launch cancelled by dispose() unwinds after the streams are closed.
    if (!_disposed) _events.state(LifecycleState.stopped);
  }

  // --- Guide button dispatch (§6.11, §6.12) --------------------------------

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
      'action=${inst.entry.launchSpec.guideAction.name} guide=${_guideState.name}',
    );

    // Guide pressed over the quick menu: from here the Guide path owns the
    // window and the input the quick menu held. A close keeps the flag, so
    // that closeActive() knows there is a window to hide.
    switch (inst.entry.launchSpec.guideAction) {
      case GuideAction.pauseMenu:
      case GuideAction.openMenu:
        _quickMenuOpen = false;
        await openGuideMenu();
      case GuideAction.background:
        // Keep the old action's meaning: return to the launcher without
        // opening UI. A live realtime client is still isolated from it.
        _quickMenuOpen = false;
        await retainSessionAtLauncher();
      case GuideAction.disconnect:
      case GuideAction.close:
        // Both historical actions terminate the local client process. The
        // launcher has no protocol proving that a remote game was closed.
        await closeActive();
    }
  }

  /// Opens the Guide surface only after exclusive input has been acknowledged.
  /// The operation is single-flight, so a held Guide button cannot open two
  /// sessions or let a late native response affect a new one.
  Future<void> openGuideMenu() => _guide.runSingleFlight(() async {
    if (_quickMenuOpening != null) await _settleQuickMenu();
    if (_disposed) return;
    final inst = _active;
    if (inst == null ||
        (inst.state != LifecycleState.running &&
            inst.state != LifecycleState.paused)) {
      return;
    }
    if (guideIsOpen) return;
    final opening = Stopwatch()..start();
    await _openGuideMenu(inst);
    Log.guide.info(
      'Guide menu ${_guideState.name} after ${opening.elapsedMilliseconds} ms',
    );
  });

  Future<void> _openGuideMenu(AppInstance inst) async {
    _launch.dropVeil();
    _guideState = GuideSessionState.acquiring;
    _publishGuideState(inst);
    if (!await _acquireInputIsolation()) {
      _reportError(
        LifecycleErrorKind.guideUnavailable,
        'input isolation not acquired',
        inst,
      );
      await _abandonQuickWindow();
      if (!identical(_active, inst)) return;
      _guideState = GuideSessionState.error;
      _publishGuideState(inst);
      _events.signal(ControllerSignal.error);
      return;
    }
    if (!identical(_active, inst)) {
      await _releaseInputIsolation();
      return;
    }

    final wasRunning = inst.state == LifecycleState.running;
    if (wasRunning && inst.isPausable) {
      if (!await _pauseForGuide(inst)) {
        if (identical(_active, inst)) {
          await _restoreInputAfterGuideFailure(inst);
        }
        return;
      }
    } else if (inst.entry.launchSpec.profile != AppProfile.realtime) {
      // A realtime client must remain on its current workspace: the
      // layer-shell surface is what puts Guide above it without switching
      // away from the fullscreen stream. Paused/background local sessions
      // still return to the launcher workspace before showing the menu.
      try {
        await _returnToLauncher();
      } catch (error) {
        await _restoreInputAfterGuideFailure(
          inst,
          reason: 'could not return to launcher: $error',
        );
        return;
      }
    }

    if (!identical(_active, inst)) {
      await _releaseInputIsolation();
      return;
    }
    // Showing is deliberately after acquisition and pause/focus. The native
    // adapter may fall back to the main Flutter view when layer-shell is not
    // available; it must not make the menu interactive before this point.
    try {
      await _guideWindow?.show();
    } catch (error) {
      await _restoreInputAfterGuideFailure(
        inst,
        reason: 'could not show Guide menu: $error',
      );
      return;
    }
    if (!identical(_active, inst)) {
      await _releaseInputIsolation();
      return;
    }
    _quickWindowUp = false;
    _guideState = GuideSessionState.open;
    _publishGuideState(inst);
    Log.guide.info('Guide menu open over "${inst.id}" (${inst.state.name})');
    _events.signal(ControllerSignal.guideMenu);
  }

  /// Leaves the menu visible state but deliberately keeps the session and its
  /// input grab. Guide can open it again; no remote session is stopped here.
  Future<void> retainSessionAtLauncher() => _guide.runAfterCurrent(() async {
    if (_quickMenuOpening != null) await _settleQuickMenu();
    if (_disposed) return;
    final inst = _active;
    if (inst == null || inst.state.isTransitioning) return;
    await _retainSessionAtLauncher(inst);
  });

  Future<void> _retainSessionAtLauncher(AppInstance inst) async {
    Log.guide.info('retaining "${inst.id}" at the launcher (no menu)');
    if (!await _acquireInputIsolation()) {
      _reportError(
        LifecycleErrorKind.retainFailed,
        'input isolation not acquired',
        inst,
      );
      await _abandonQuickWindow();
      if (!identical(_active, inst)) return;
      _guideState = GuideSessionState.error;
      _publishGuideState(inst);
      _events.signal(ControllerSignal.error);
      return;
    }
    try {
      _quickWindowUp = false;
      await _guideWindow?.hide();
      if (!identical(_active, inst)) {
        await _releaseInputIsolation();
        return;
      }
      await _returnToLauncher();
      if (!identical(_active, inst)) {
        await _releaseInputIsolation();
        return;
      }
      _guideState = GuideSessionState.retained;
      Log.guide.info('session "${inst.id}" retained at the launcher');
      _publishGuideState(inst);
      _events.signal(ControllerSignal.home);
    } catch (error) {
      _guideState = GuideSessionState.error;
      _publishGuideState(inst);
      _reportError(LifecycleErrorKind.retainFailed, error, inst);
      _events.signal(ControllerSignal.error);
    }
  }

  // --- Quick menu (no pause) -----------------------------------------------

  bool _quickMenuOpen = false;
  bool get quickMenuOpen => _quickMenuOpen;

  /// The quick menu has shown the window and nothing has taken or hidden it
  /// yet. Outlives [_quickMenuOpen] while the Guide takes over.
  bool _quickWindowUp = false;

  Future<void> _hideQuickWindow() async {
    if (!_quickWindowUp) return;
    _quickWindowUp = false;
    try {
      await _guideWindow?.hide();
    } catch (error) {
      _reportError(LifecycleErrorKind.quickMenuStuck, error);
    }
  }

  /// A takeover without the grab: hide the quick menu's window, then give the
  /// input back to the application.
  Future<void> _abandonQuickWindow() async {
    if (!_quickWindowUp) return;
    await _hideQuickWindow();
    try {
      await _releaseInputIsolation();
    } catch (error) {
      _reportError(LifecycleErrorKind.inputStuck, error);
    }
  }

  /// Tells a backend that tunes its interception (InputPlumber) whether an
  /// application owns the screen. Backends without the notion ignore it.
  void _setForeground(bool foreground) {
    final Object? service = _guide.service;
    if (service is InputForegroundAware) {
      unawaited(
        service.setApplicationForeground(foreground).catchError((Object _) {}),
      );
    }
  }

  /// Opens the quick menu above the running application. Unlike the Guide it
  /// never sends SIGSTOP and leaves the compositor focus alone: only the input
  /// is isolated and the Guide window shown. False when it cannot open.
  Future<bool> openQuickMenu() async {
    final inst = _active;
    if (inst == null ||
        inst.state != LifecycleState.running ||
        _guide.busy ||
        _guideState != GuideSessionState.closed ||
        _quickMenuOpen ||
        _quickMenuOpening != null) {
      return false;
    }
    final opening = _openQuickMenu(inst);
    _quickMenuOpening = opening;
    try {
      return await opening;
    } finally {
      _quickMenuOpening = null;
    }
  }

  /// The opening in flight. It is not a Guide operation, so that a Guide press
  /// is not dropped: the Guide waits for it, then takes over.
  Future<bool>? _quickMenuOpening;

  Future<void> _settleQuickMenu() async {
    try {
      await _quickMenuOpening;
    } catch (error) {
      Log.quickMenu.warning('quick menu opening failed: $error');
    }
  }

  Future<bool> _openQuickMenu(AppInstance inst) async {
    // The Guide took over meanwhile: it owns the window and the input.
    bool guideTookOver() =>
        _guide.busy || _guideState != GuideSessionState.closed;
    bool sessionGone() =>
        _disposed ||
        !identical(_active, inst) ||
        inst.state != LifecycleState.running;

    final opening = Stopwatch()..start();
    Log.quickMenu.info('quick menu requested over "${inst.id}"');
    if (!await _acquireInputIsolation()) {
      if (!guideTookOver()) {
        _reportError(
          LifecycleErrorKind.quickMenuUnavailable,
          'input isolation not acquired',
          inst,
        );
      }
      return false;
    }
    var shown = false;
    Object? showError;
    if (!sessionGone() && !guideTookOver()) {
      try {
        await _guideWindow?.show();
        shown = true;
        _quickWindowUp = true;
      } catch (error) {
        showError = error;
      }
    }
    // Checked first: a Guide waiting on a gone session will not use the grab.
    if (sessionGone()) {
      if (shown) await _hideQuickWindow();
      await _releaseInputIsolation();
      return false;
    }
    if (guideTookOver()) return false;
    if (showError != null) {
      _reportError(LifecycleErrorKind.quickMenuUnavailable, showError, inst);
      await _releaseInputIsolation();
      return false;
    }
    _quickMenuOpen = true;
    _launch.dropVeil();
    _events.state(inst.state);
    Log.quickMenu.info(
      'quick menu open after ${opening.elapsedMilliseconds} ms',
    );
    return true;
  }

  Future<void> closeQuickMenu() async {
    if (!_quickMenuOpen) return;
    Log.quickMenu.info('quick menu closing');
    _quickMenuOpen = false;
    _quickWindowUp = false;
    try {
      await _guideWindow?.hide();
    } catch (error) {
      _reportError(LifecycleErrorKind.quickMenuStuck, error);
    }
    if (_guideState == GuideSessionState.closed) {
      await _releaseInputIsolation();
    }
  }

  // --- Pause / resume (§6.8) ----------------------------------------------

  Future<void> pause() async {
    final inst = _active;
    if (inst == null || inst.state != LifecycleState.running) return;
    if (!inst.isPausable) return;

    if (!await _pauseGroup(inst, context: 'pause')) return;
    _events.signal(ControllerSignal.pausedOverlay);
  }

  Future<void> resume() => returnToSession();

  /// Returns focus to the application and releases input only after all Guide
  /// buttons/axes are neutral. For realtime clients this never sends SIGCONT
  /// (and, importantly, never sends SIGSTOP in the first place).
  Future<void> returnToSession() => _guide.runAfterCurrent(() async {
    final inst = _active;
    if (inst == null ||
        (inst.state != LifecycleState.paused &&
            !(inst.state == LifecycleState.running && guideSessionActive))) {
      return;
    }
    await _returnToSession(inst);
  });

  Future<void> _returnToSession(AppInstance inst) async {
    Log.guide.info('returning to "${inst.id}" (${inst.state.name})');
    final returning = Stopwatch()..start();
    _guideState = GuideSessionState.returning;
    _publishGuideState(inst);
    try {
      await _guideWindow?.hide();
      if (!identical(_active, inst)) {
        await _releaseInputIsolation();
        return;
      }
      if (inst.state == LifecycleState.paused) {
        _emit(inst, LifecycleState.resuming);
        if (!_process.resume(inst.scope)) {
          throw StateError('could not resume process group');
        }
        if (!_process.isAlive(inst.scope)) {
          throw StateError('application exited while resuming');
        }
      }
      if (!identical(_active, inst)) {
        await _releaseInputIsolation();
        return;
      }
      await _compositor.showApplication(inst.windowId);
      if (!_process.isAlive(inst.scope)) {
        throw StateError('application exited while returning to session');
      }
      if (inst.state == LifecycleState.resuming) {
        await _clearPersisted();
        _emit(inst, LifecycleState.running);
      }
      if (!identical(_active, inst)) {
        await _releaseInputIsolation();
        return;
      }
      if (!await _releaseInputIsolation()) {
        // The worker keeps its grab after a release timeout. Leave the menu
        // actionable rather than pretending the application can receive input.
        _guideState = GuideSessionState.open;
        _publishGuideState(inst);
        try {
          await _guideWindow?.show();
        } catch (_) {}
        _events.signal(ControllerSignal.guideMenu);
        return;
      }
      _guideState = GuideSessionState.closed;
      _publishGuideState(inst);
      Log.guide.info(
        'back in "${inst.id}" (${inst.state.name}) after ${returning.elapsedMilliseconds} ms',
      );
      _events.signal(ControllerSignal.home);
    } catch (error) {
      if (!identical(_active, inst)) {
        try {
          await _releaseInputIsolation();
        } catch (_) {}
        return;
      }
      Log.lifecycle.warning('could not return to "${inst.id}": $error');
      bool processAlive;
      try {
        processAlive = _process.isAlive(inst.scope);
      } catch (_) {
        processAlive = false;
      }
      if (!processAlive ||
          (inst.state == LifecycleState.resuming && identical(_active, inst))) {
        await _failActive(
          inst,
          LifecycleErrorKind.returnFailed,
          'application could not be restored safely: $error',
        );
      } else {
        _reportError(LifecycleErrorKind.returnFailed, error, inst);
        // The realtime process is healthy; keep the grab and the menu rather
        // than killing it because focus/presentation failed.
        _guideState = GuideSessionState.open;
        _publishGuideState(inst);
        try {
          await _guideWindow?.show();
        } catch (_) {}
        _events.signal(ControllerSignal.guideMenu);
      }
    }
  }

  // --- Close (§6.9) --------------------------------------------------------

  Future<void> closeActive() async {
    // Runs after an in-flight Guide operation instead of dropping the request.
    await _guide.waitIdle();
    final inst = _active;
    bool closable() =>
        identical(_active, inst) &&
        (inst?.state == LifecycleState.starting ||
            inst?.state == LifecycleState.running ||
            inst?.state == LifecycleState.paused);
    if (inst == null || !closable()) return;

    // Never tear down a healthy process because the presentation failed. A
    // close requested from the menu must first make the menu non-visible.
    if (guideSessionActive || _quickMenuOpen) {
      try {
        await _guideWindow?.hide();
      } catch (error) {
        _reportError(LifecycleErrorKind.closeFailed, error, inst);
        return;
      }
      _quickMenuOpen = false;
      _quickWindowUp = false;
      // Another close or a natural exit may have run meanwhile.
      if (!closable()) return;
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
        );
        return;
      }
      if (!continued) {
        await _failActive(
          inst,
          LifecycleErrorKind.closeFailed,
          'could not resume process group for close',
        );
        return;
      }
    }
    Log.lifecycle.info('closing "${inst.id}" on request');
    _emit(inst, LifecycleState.stopping);
    try {
      await _process.terminate(inst.scope, _options.closeTimeout);
      await _clearPersisted();
      await _returnToLauncher();
      // A refused release is reported by the coordinator.
      await _releaseInputIsolation();
    } catch (e) {
      await _failActive(
        inst,
        LifecycleErrorKind.closeFailed,
        'could not close application: $e',
      );
      return;
    }
    if (inst.state.canTransitionTo(LifecycleState.stopped)) {
      _emit(inst, LifecycleState.stopped);
    }
    _guideState = GuideSessionState.closed;
    _publishGuideState(inst);
    _finalize(inst);
    Log.lifecycle.info('"${inst.id}" closed');
    _events.signal(ControllerSignal.home);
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
      await _teardown(
        inst,
        terminate: false,
        clearPersisted: true,
        hideGuide: true,
        releaseIsolation: true,
        signal: ControllerSignal.home,
        suffix: ' after exit',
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

  void _onWindowEvent(CompositorWindowEvent e) {
    _windows.handleEvent(e);
    final inst = _active;
    final current = inst?.windowId;
    if (inst == null || current == null) return;
    if (e.change == CompositorWindowChange.closed && e.window.id == current) {
      Log.lifecycle.info('window $current of "${inst.id}" closed');
      inst.detachWindow();
    }
    if (e.change == CompositorWindowChange.opened &&
        e.window.id != current &&
        _windows.owns(inst, e.window)) {
      unawaited(_adoptWindow(inst, e.window));
    }
  }

  /// A process of the application opened another window after the first one
  /// (an AppImage frontend that starts the real game, for instance). The
  /// newest window becomes the application's: under gamescope, the first one
  /// alone would stay on screen while the game renders unseen.
  Future<void> _adoptWindow(AppInstance inst, CompositorWindow window) async {
    try {
      await _compositor.adoptApplicationWindow(window.id);
      if (!identical(_active, inst)) return;
      inst.attachWindow(window);
      Log.lifecycle.info(
        'adopted window ${window.id} (pid ${window.pid}) of "${inst.id}"',
      );
    } catch (e) {
      _reportError(LifecycleErrorKind.displayFailed, e, inst);
    }
  }

  // --- Display wake on controller activity (§8, Annexe A) ------------------

  late final _waker = DisplayWaker(_compositor);

  Future<void> wakeDisplay() => _waker.wake();

  // --- Startup ---------------------------------------------------------------

  /// Puts the launcher on screen at startup. Under Sway the configuration
  /// already places it on its workspace; gamescope shows nothing until a
  /// client asks, so the launcher must present itself. Its window may not be
  /// mapped yet when the compositor connects: retry until [timeout]. A session
  /// resumed by [recoverOrphans] keeps the screen.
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

  /// Unfreezes an application left paused by a launcher that crashed.
  Future<void> recoverOrphans() async {
    final recovery = PausedSessionRecovery(
      store: _pausedStore,
      process: _process,
      onReport: _reportError,
    );
    if (!await recovery.run()) return;
    try {
      await _returnToLauncher();
    } catch (e) {
      _reportError(LifecycleErrorKind.homeUnavailable, e);
    }
  }

  // --- Guide hand-off helpers ----------------------------------------------

  Future<bool> _acquireInputIsolation() => _guide.acquire();

  Future<bool> _releaseInputIsolation() => _guide.release();

  Future<bool> _pauseForGuide(AppInstance inst) =>
      _pauseGroup(inst, context: 'Guide');

  /// Single pause sequence: pausing, persist, SIGSTOP, liveness check, return
  /// to the launcher, paused. Any failure clears the persisted record (when it
  /// was written) and fails the session via [_failActive].
  Future<bool> _pauseGroup(AppInstance inst, {required String context}) async {
    Log.lifecycle.info('pausing "${inst.id}" for $context (SIGSTOP)');
    _emit(inst, LifecycleState.pausing);
    if (!await _persistPaused(inst)) return false;
    String? failure;
    var kind = LifecycleErrorKind.pauseFailed;
    try {
      if (!_process.pause(inst.scope)) {
        failure = 'could not stop process group';
      } else if (!_process.isAlive(inst.scope)) {
        failure = 'application exited while pausing';
        kind = LifecycleErrorKind.appStopped;
      }
    } catch (error) {
      failure = 'could not pause application for $context: $error';
    }
    if (failure == null) {
      try {
        await _returnToLauncher();
        _emit(inst, LifecycleState.paused);
        return true;
      } catch (error) {
        failure = 'could not return to launcher after pause: $error';
      }
    }
    try {
      await _clearPersisted();
    } catch (error) {
      Log.lifecycle.warning('could not clear paused session: $error');
    }
    await _failActive(inst, kind, failure);
    return false;
  }

  Future<void> _restoreInputAfterGuideFailure(
    AppInstance inst, {
    String? reason,
  }) async {
    if (reason != null) {
      _reportError(LifecycleErrorKind.guideUnavailable, reason, inst);
    }
    // A presentation error is not an application error. Try to restore the
    // previous foreground state, but keep a paused app if releasing the grab
    // is not acknowledged: that is safer than a running app with lost input.
    if (!identical(_active, inst)) {
      try {
        await _releaseInputIsolation();
      } catch (error) {
        _reportError(LifecycleErrorKind.inputStuck, error);
      }
      return;
    }
    if (inst.state == LifecycleState.paused) {
      try {
        _emit(inst, LifecycleState.resuming);
        if (!_process.resume(inst.scope) || !_process.isAlive(inst.scope)) {
          throw StateError('could not resume application after Guide error');
        }
        await _compositor.showApplication(inst.windowId);
        await _clearPersisted();
        _emit(inst, LifecycleState.running);
      } catch (error) {
        Log.lifecycle.warning('could not restore after Guide error: $error');
        if (identical(_active, inst)) {
          await _failActive(
            inst,
            LifecycleErrorKind.returnFailed,
            'application could not be restored safely',
          );
          return;
        }
      }
    }
    if (inst.state == LifecycleState.running) {
      await _hideQuickWindow();
      try {
        await _releaseInputIsolation();
      } catch (error) {
        _reportError(LifecycleErrorKind.inputStuck, error);
      }
      if (!identical(_active, inst)) return;
    }
    _guideState = GuideSessionState.error;
    _publishGuideState(inst);
    _events.signal(ControllerSignal.error);
  }

  // --- Helpers -------------------------------------------------------------

  Future<void> _returnToLauncher() => _compositor.showLauncher();

  Future<void> _failActive(
    AppInstance inst,
    LifecycleErrorKind kind,
    String reason,
  ) async {
    Log.lifecycle.severe('"${inst.id}" failed: $reason');
    _reportError(kind, reason, inst);
    if (inst.state.canTransitionTo(LifecycleState.failed)) {
      _emit(inst, LifecycleState.failed);
    }
    await _teardown(
      inst,
      terminate: true,
      clearPersisted: true,
      hideGuide: true,
      releaseIsolation: true,
      signal: ControllerSignal.error,
      suffix: ' after lifecycle failure',
      markStopped: true,
    );
  }

  /// Shared end of session: [SessionCleanup] runs the guarded steps, then
  /// [_active] is always reset by [_finalize] and [signal] published.
  Future<void> _teardown(
    AppInstance inst, {
    required bool terminate,
    required bool clearPersisted,
    required bool hideGuide,
    required bool releaseIsolation,
    required ControllerSignal signal,
    String suffix = '',
    String terminateLabel = 'Could not terminate application',
    bool markStopped = false,
  }) async {
    Log.lifecycle.info(
      'teardown "${inst.id}": terminate=$terminate hideGuide=$hideGuide '
      'releaseIsolation=$releaseIsolation signal=${signal.name}$suffix',
    );
    await _cleanup.run(
      inst,
      terminate: terminate,
      clearPersisted: clearPersisted,
      hideGuide: hideGuide,
      releaseIsolation: releaseIsolation,
      alreadyReported: signal == ControllerSignal.error,
      suffix: suffix,
      terminateLabel: terminateLabel,
    );
    if (markStopped && inst.state.canTransitionTo(LifecycleState.stopped)) {
      _emit(inst, LifecycleState.stopped);
    }
    _finalize(inst);
    Log.lifecycle.info('teardown "${inst.id}" done');
    _events.signal(signal);
  }

  void _emit(AppInstance inst, LifecycleState to) {
    final from = inst.state;
    inst.transitionTo(to);
    Log.lifecycle.info(
      '"${inst.id}" ${from.name} -> ${to.name} (pid=${inst.pid})',
    );
    _events.state(inst.state);
    if (identical(_exitDeferred, inst) &&
        (to == LifecycleState.running || to == LifecycleState.paused)) {
      _exitDeferred = null;
      // After the Guide operation, so that it cannot show over the teardown.
      unawaited(_guide.waitIdle().then((_) => _handleNaturalExit(inst)));
    }
  }

  void _publishGuideState(AppInstance inst) => _events.state(inst.state);

  void _finalize(AppInstance inst) {
    if (identical(_active, inst)) {
      _active = null;
      _exitDeferred = null;
      _quickMenuOpen = false;
      _quickWindowUp = false;
      _launch.dropVeil();
      _setForeground(false);
      _guideState = GuideSessionState.closed;
    }
  }

  Future<bool> _persistPaused(AppInstance inst) async {
    try {
      await _pausedStore.write(inst.identity);
      return true;
    } catch (e) {
      await _failActive(
        inst,
        LifecycleErrorKind.pauseFailed,
        'paused session could not be persisted: $e',
      );
      return false;
    }
  }

  Future<void> _clearPersisted() => _pausedStore.clear();

  Future<void> dispose() async {
    Log.lifecycle.info('controller dispose (active=${_active?.id})');
    _disposed = true;
    final guideOperation = _guide.operation;
    if (guideOperation != null) {
      try {
        await guideOperation;
      } catch (error) {
        Log.lifecycle.warning('Guide operation failed while disposing: $error');
      }
    }
    await _settleQuickMenu();
    await _windowSub?.cancel();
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
