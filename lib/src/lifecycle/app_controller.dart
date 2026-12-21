// Layer 4 — AppController: the lifecycle source of truth (§6).
//
// Orchestrates the whole "launch → correlate window → run → pause/resume →
// close" flow, driving the compositor through [CompositorPort] and signalling process groups. The UI and
// the input layer talk only to this controller; they never touch the compositor or FFI
// directly. Enforces "one active application at a time" (§6.10).

import 'dart:async';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/file_paused_session_store.dart';
import 'package:switch_launcher/src/lifecycle/guide_input_coordinator.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/process_launcher.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

enum ControllerSignal { home, guideMenu, pausedOverlay, launching, error }

class AppController {
  AppController({
    required CompositorPort compositor,
    required LifecycleOptions options,
    ProcessPort? process,
    PausedSessionStore? pausedStore,
    InputIsolationService? inputIsolation,
    GuideWindowPort? guideWindow,
  }) : _compositor = compositor,
       _options = options,
       _process = process ?? ProcessLauncher(),
       _pausedStore = pausedStore ?? FilePausedSessionStore(),
       _guideWindow = guideWindow {
    _guide = GuideInputCoordinator(
      service: inputIsolation,
      timeout: () => _options.isolationTimeout,
      onError: _reportError,
    );
    _windowSub = _compositor.onWindow.listen(_onWindowEvent);
  }

  final CompositorPort _compositor;
  LifecycleOptions _options;
  final ProcessPort _process;
  final PausedSessionStore _pausedStore;
  late final GuideInputCoordinator _guide;
  final GuideWindowPort? _guideWindow;

  StreamSubscription<CompositorWindowEvent>? _windowSub;
  Completer<CompositorWindow>? _windowCompleter;
  AppInstance? _windowCompleterOwner;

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

  /// Launch requested, process not followed yet (Steam client starting).
  CatalogApplication? _pending;

  /// B pressed while [_pending]: the process port gives up at its next poll.
  bool _launchCancelled = false;

  /// A launch waiting for its process (Steam client starting).
  bool get hasPendingLaunch => _active == null && _pending != null;

  /// Gives up a launch still waiting for its process; no-op otherwise.
  void cancelPendingLaunch() {
    if (hasPendingLaunch) _launchCancelled = true;
  }

  /// See [LifecycleSnapshot.launching].
  bool _veil = false;

  bool get _veiled {
    final inst = _active;
    if (inst == null) return _pending != null;
    final showing =
        inst.state == LifecycleState.starting ||
        inst.state == LifecycleState.running;
    // Pure: the veil is cleared explicitly when the Guide or quick menu opens
    // (it never returns once the player is back at the launcher).
    return _veil &&
        showing &&
        _guideState == GuideSessionState.closed &&
        !_quickMenuOpen;
  }

  LifecycleSnapshot get snapshot {
    final instance = _active;
    final pending = _pending;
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
            pid: instance.pid,
            pgid: instance.pgid,
            conId: instance.conId,
            guideState: _guideState,
            inputIsolationState:
                _guide.service?.isolationState ?? InputIsolationState.released,
            inputIsolationGeneration: _guide.generation,
          );
  }

  final _stateCtrl = StreamController<LifecycleState>.broadcast();
  final _signalCtrl = StreamController<ControllerSignal>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();
  bool _disposed = false;

  Stream<LifecycleState> get onState => _stateCtrl.stream;
  Stream<ControllerSignal> get onSignal => _signalCtrl.stream;
  Stream<String> get onError => _errorCtrl.stream;

  /// Met à jour uniquement les paramètres nécessaires au cycle de vie.
  void updateOptions(LifecycleOptions next) {
    _options = next;
  }

  // --- Launch (§6.5) -------------------------------------------------------

  bool _launchReserved = false;

  /// Les erreurs destinées à l'UI sont aussi journalisées (une seule source).
  void _reportError(String message) {
    Log.lifecycle.warning(message);
    if (!_errorCtrl.isClosed) _errorCtrl.add(message);
  }

  Future<void> launch(CatalogApplication entry) async {
    if (_active != null || _launchReserved || _guide.busy) {
      Log.lifecycle.warning(
        'launch "${entry.id}" ignored: active=${_active?.id} '
        'reserved=$_launchReserved guideBusy=${_guide.busy}',
      );
      _reportError('An application is already active; ignoring launch.');
      return;
    }
    // Réserver avant le premier await : deux pressions A ne peuvent pas
    // créer deux sessions concurrentes.
    _launchReserved = true;
    final launching = Stopwatch()..start();
    Log.lifecycle.info(
      'launch "${entry.id}" (${entry.title}), profile=${entry.launchSpec.profile.name} '
      'fullscreen=${entry.launchSpec.fullscreen} steam=${entry.launchSpec.steamAppId}',
    );
    _pending = entry;
    _launchCancelled = false;
    _veil = true;
    _stateCtrl.add(LifecycleState.stopped);
    _signalCtrl.add(ControllerSignal.launching);

    late AppInstance inst;
    try {
      final res = await _process.launch(
        entry,
        isCancelled: () => _disposed || _launchCancelled,
      );
      inst = AppInstance(
        entry: entry,
        process: res.process,
        pid: res.pid,
        pgid: res.pgid,
        startTimeTicks: res.startTimeTicks,
        tree: res.tree,
        state: LifecycleState.starting,
      );
    } on ProcessLaunchCancelledException {
      Log.lifecycle.info(
        'launch "${entry.id}" cancelled before the process was followed',
      );
      _launchReserved = false;
      _clearPending();
      if (!_disposed) _signalCtrl.add(ControllerSignal.home);
      return;
    } on ProcessLaunchException catch (e) {
      Log.lifecycle.warning('launch "${entry.id}" refused: ${e.message}');
      _launchReserved = false;
      _clearPending();
      _reportError(e.message);
      _signalCtrl.add(ControllerSignal.home);
      return;
    } catch (e, st) {
      Log.lifecycle.severe('launch "${entry.id}": spawn failed', e, st);
      _launchReserved = false;
      _clearPending();
      _reportError('Failed to spawn "${entry.title}": $e');
      _signalCtrl.add(ControllerSignal.home);
      return;
    }

    _active = inst;
    _pending = null;
    Log.lifecycle.info(
      'process followed: pid=${inst.pid} pgid=${inst.pgid} tree=${inst.tree} '
      '(${launching.elapsedMilliseconds} ms since launch)',
    );
    _emit(inst, LifecycleState.starting);
    _watchExit(inst);

    try {
      final node = await _awaitWindow(
        inst,
        inst.tree ? _options.steamWindowTimeout : _options.launchTimeout,
      );
      // closeActive() may have completed while the compositor was being polled.
      if (!identical(_active, inst)) return;
      if (node == null) {
        Log.lifecycle.warning(
          'no window for pid=${inst.pid} pgid=${inst.pgid} after '
          '${launching.elapsedMilliseconds} ms (alive=${_process.groupAlive(inst.pgid, tree: inst.tree)})',
        );
        await _failStartup(inst, 'no window appeared within timeout');
        return;
      }
      Log.lifecycle.info(
        'window found: con_id=${node.id} app_id=${node.appId} '
        'class=${node.windowClass} pid=${node.pid} '
        '(${launching.elapsedMilliseconds} ms since launch)',
      );

      inst.attachWindow(
        conId: node.id,
        appId: node.appId,
        windowClass: node.windowClass,
      );

      await _compositor.presentApplication(
        node.id,
        fullscreen: entry.launchSpec.fullscreen,
      );

      Log.lifecycle.info(
        'presented "${inst.id}" (${launching.elapsedMilliseconds} ms since launch)',
      );
      _emit(inst, LifecycleState.running);
      _setForeground(true);
    } catch (e, st) {
      Log.lifecycle.severe('launch "${entry.id}": setup failed', e, st);
      if (identical(_active, inst)) {
        await _failStartup(inst, 'lifecycle setup failed: $e');
      }
    } finally {
      _launchReserved = false;
    }
  }

  /// Détecte l'apparition de la fenêtre : réactif aux événements du
  /// compositeur, avec un repli par polling toutes les 150 ms.
  Future<CompositorWindow?> _awaitWindow(
    AppInstance inst,
    Duration timeout,
  ) async {
    final completer = Completer<CompositorWindow>();
    _windowCompleter = completer;
    _windowCompleterOwner = inst;
    final deadline = DateTime.now().add(timeout);

    Future<CompositorWindow?> lookup({required bool report}) async {
      final pids = _process.windowPids(inst.pgid, tree: inst.tree)
        ..add(inst.pid);
      try {
        return await _compositor.findWindow(pids);
      } catch (e) {
        if (report) _reportError('window lookup failed during startup: $e');
        return null;
      }
    }

    try {
      final first = await lookup(report: false);
      if (first != null) return first;

      while (DateTime.now().isBefore(deadline)) {
        if (_disposed ||
            !identical(_active, inst) ||
            inst.state == LifecycleState.failed) {
          break;
        }
        if (!_process.groupAlive(inst.pgid, tree: inst.tree)) break;

        final timer = Completer<void>();
        final t = Timer(const Duration(milliseconds: 150), timer.complete);
        try {
          await Future.any<Object?>([completer.future, timer.future]);
        } finally {
          t.cancel();
        }
        if (completer.isCompleted) return await completer.future;

        final node = await lookup(report: true);
        if (node != null) return node;
      }
      return null;
    } finally {
      if (identical(_windowCompleter, completer)) {
        _windowCompleter = null;
        _windowCompleterOwner = null;
      }
    }
  }

  Future<void> _failStartup(AppInstance inst, String reason) async {
    // A close or a newer session already owns the registry. Late startup
    // results must never transition that session or publish stale errors.
    if (!identical(_active, inst)) return;
    Log.lifecycle.warning('startup of "${inst.id}" failed: $reason');
    if (identical(_windowCompleterOwner, inst)) {
      _windowCompleter = null;
      _windowCompleterOwner = null;
    }
    _emit(inst, LifecycleState.failed);
    _reportError('Launch of "${inst.entry.title}" failed: $reason');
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
    _pending = null;
    _veil = false;
    // A launch cancelled by dispose() unwinds after the streams are closed.
    if (!_disposed) _stateCtrl.add(LifecycleState.stopped);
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

    switch (inst.entry.launchSpec.guideAction) {
      case GuideAction.pauseMenu:
      case GuideAction.openMenu:
        await openGuideMenu();
      case GuideAction.background:
        // Keep the old action's meaning: return to the launcher without
        // opening UI. A live realtime client is still isolated from it.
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
    _veil = false;
    _guideState = GuideSessionState.acquiring;
    _publishGuideState(inst);
    if (!await _acquireInputIsolation()) {
      Log.guide.warning('Guide: input isolation not acquired, menu not opened');
      _guideState = GuideSessionState.error;
      _publishGuideState(inst);
      _signalCtrl.add(ControllerSignal.error);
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
    _guideState = GuideSessionState.open;
    _publishGuideState(inst);
    Log.guide.info('Guide menu open over "${inst.id}" (${inst.state.name})');
    _signalCtrl.add(ControllerSignal.guideMenu);
  }

  /// Leaves the menu visible state but deliberately keeps the session and its
  /// input grab. Guide can open it again; no remote session is stopped here.
  Future<void> retainSessionAtLauncher() => _guide.runAfterCurrent(() async {
    final inst = _active;
    if (inst == null || inst.state.isTransitioning) return;
    await _retainSessionAtLauncher(inst);
  });

  Future<void> _retainSessionAtLauncher(AppInstance inst) async {
    Log.guide.info('retaining "${inst.id}" at the launcher (no menu)');
    if (!await _acquireInputIsolation()) {
      _guideState = GuideSessionState.error;
      _publishGuideState(inst);
      _signalCtrl.add(ControllerSignal.error);
      return;
    }
    try {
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
      _signalCtrl.add(ControllerSignal.home);
    } catch (error) {
      _guideState = GuideSessionState.error;
      _publishGuideState(inst);
      _reportError('Could not retain session at launcher: $error');
      _signalCtrl.add(ControllerSignal.error);
    }
  }

  // --- Quick menu (no pause) -----------------------------------------------

  bool _quickMenuOpen = false;
  bool get quickMenuOpen => _quickMenuOpen;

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
        _quickMenuOpen) {
      return false;
    }
    final opening = Stopwatch()..start();
    Log.quickMenu.info('quick menu requested over "${inst.id}"');
    if (!await _acquireInputIsolation()) {
      Log.quickMenu.warning('quick menu: input isolation not acquired');
      return false;
    }
    try {
      await _guideWindow?.show();
    } catch (error) {
      _reportError('Could not show quick menu: $error');
      await _releaseInputIsolation();
      return false;
    }
    if (!identical(_active, inst)) {
      await _releaseInputIsolation();
      return false;
    }
    _quickMenuOpen = true;
    _veil = false;
    _stateCtrl.add(inst.state);
    Log.quickMenu.info(
      'quick menu open after ${opening.elapsedMilliseconds} ms',
    );
    return true;
  }

  Future<void> closeQuickMenu() async {
    if (!_quickMenuOpen) return;
    Log.quickMenu.info('quick menu closing');
    _quickMenuOpen = false;
    try {
      await _guideWindow?.hide();
    } catch (error) {
      _reportError('Could not hide quick menu: $error');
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
    _signalCtrl.add(ControllerSignal.pausedOverlay);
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
        if (!_process.continueGroup(inst.pgid, tree: inst.tree)) {
          throw StateError('could not resume process group');
        }
        if (!_process.groupAlive(inst.pgid, tree: inst.tree)) {
          throw StateError('application exited while resuming');
        }
      }
      if (!identical(_active, inst)) {
        await _releaseInputIsolation();
        return;
      }
      await _compositor.showApplication(inst.conId);
      if (!_process.groupAlive(inst.pgid, tree: inst.tree)) {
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
        _signalCtrl.add(ControllerSignal.guideMenu);
        return;
      }
      _guideState = GuideSessionState.closed;
      _publishGuideState(inst);
      Log.guide.info(
        'back in "${inst.id}" (${inst.state.name}) after ${returning.elapsedMilliseconds} ms',
      );
      _signalCtrl.add(ControllerSignal.home);
    } catch (error) {
      if (!identical(_active, inst)) {
        try {
          await _releaseInputIsolation();
        } catch (_) {}
        return;
      }
      _reportError('Could not return to application: $error');
      bool processAlive;
      try {
        processAlive = _process.groupAlive(inst.pgid, tree: inst.tree);
      } catch (_) {
        processAlive = false;
      }
      if (!processAlive ||
          (inst.state == LifecycleState.resuming && identical(_active, inst))) {
        await _failActive(inst, 'application could not be restored safely');
      } else {
        // The realtime process is healthy; keep the grab and the menu rather
        // than killing it because focus/presentation failed.
        _guideState = GuideSessionState.open;
        _publishGuideState(inst);
        try {
          await _guideWindow?.show();
        } catch (_) {}
        _signalCtrl.add(ControllerSignal.guideMenu);
      }
    }
  }

  // --- Close (§6.9) --------------------------------------------------------

  Future<void> closeActive() async {
    // Runs after an in-flight Guide operation instead of dropping the request.
    await _guide.waitIdle();
    final inst = _active;
    if (inst == null || inst.state.isTransitioning) return;
    if (inst.state != LifecycleState.starting &&
        inst.state != LifecycleState.running &&
        inst.state != LifecycleState.paused) {
      return;
    }

    // Never tear down a healthy process because the presentation failed. A
    // close requested from the menu must first make the menu non-visible.
    if (guideSessionActive) {
      try {
        await _guideWindow?.hide();
      } catch (error) {
        _reportError('Could not hide Guide menu before close: $error');
        return;
      }
    }

    if (inst.state == LifecycleState.paused) {
      bool continued;
      try {
        continued = _process.continueGroup(inst.pgid, tree: inst.tree);
      } catch (error) {
        await _failActive(
          inst,
          'could not resume process group for close: $error',
        );
        return;
      }
      if (!continued) {
        await _failActive(inst, 'could not resume process group for close');
        return;
      }
    }
    Log.lifecycle.info('closing "${inst.id}" on request');
    _emit(inst, LifecycleState.stopping);
    try {
      await _process.terminateGroup(
        inst.pgid,
        _options.closeTimeout,
        tree: inst.tree,
      );
      await _clearPersisted();
      await _returnToLauncher();
      if (!await _releaseInputIsolation()) {
        _reportError(
          'Application closed, but input isolation could not be released.',
        );
      }
    } catch (e) {
      await _failActive(inst, 'could not close application: $e');
      return;
    }
    if (inst.state.canTransitionTo(LifecycleState.stopped)) {
      _emit(inst, LifecycleState.stopped);
    }
    _guideState = GuideSessionState.closed;
    _publishGuideState(inst);
    _finalize(inst);
    Log.lifecycle.info('"${inst.id}" closed');
    _signalCtrl.add(ControllerSignal.home);
  }

  // --- Natural termination / crash watching (§6.9) -------------------------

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
      while (!_disposed && _process.groupAlive(inst.pgid, tree: inst.tree)) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }

      if (_disposed || _active != inst) return;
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
    _reportError('Could not observe process ${inst.pid}: $error');
    // A failed exit future is not proof that descendants stopped. Keep the
    // same group-based policy and let the normal watcher resolve it.
    if (!_process.groupAlive(inst.pgid, tree: inst.tree) &&
        inst.state.isActive) {
      // Reuse the complete natural-exit cleanup. Finalizing directly here
      // would leave a visible Guide layer, a paused-session record or an
      // EVIOCGRAB held after an exit-observer error.
      unawaited(_handleNaturalExit(inst));
    }
  }

  void _onWindowEvent(CompositorWindowEvent e) {
    final inst = _active;

    // Détection événementielle de la nouvelle fenêtre pendant le démarrage
    if (_windowCompleter != null &&
        !_windowCompleter!.isCompleted &&
        inst != null &&
        identical(_windowCompleterOwner, inst) &&
        (e.change == CompositorWindowChange.opened ||
            e.change == CompositorWindowChange.focused)) {
      if (_ownsWindow(inst, e.window)) _windowCompleter!.complete(e.window);
    }

    if (inst == null || inst.conId == null) return;
    if (e.change == CompositorWindowChange.closed &&
        e.window.id == inst.conId) {
      Log.lifecycle.info('window ${inst.conId} of "${inst.id}" closed');
      inst.detachWindow();
    }
    if (e.change == CompositorWindowChange.opened &&
        e.window.id != inst.conId &&
        _ownsWindow(inst, e.window)) {
      unawaited(_adoptWindow(inst, e.window));
    }
  }

  bool _ownsWindow(AppInstance inst, CompositorWindow window) {
    final pid = window.pid;
    return pid != null &&
        (pid == inst.pid ||
            _process.windowPids(inst.pgid, tree: inst.tree).contains(pid));
  }

  /// A process of the application opened another window after the first one
  /// (an AppImage frontend that starts the real game, for instance). The
  /// newest window becomes the application's: under gamescope, the first one
  /// alone would stay on screen while the game renders unseen.
  Future<void> _adoptWindow(AppInstance inst, CompositorWindow window) async {
    try {
      await _compositor.adoptApplicationWindow(window.id);
      if (!identical(_active, inst)) return;
      inst.attachWindow(
        conId: window.id,
        appId: window.appId,
        windowClass: window.windowClass,
      );
      Log.lifecycle.info(
        'adopted window ${window.id} (pid ${window.pid}) of "${inst.id}"',
      );
    } catch (e) {
      _reportError('could not adopt window of "${inst.entry.title}": $e');
    }
  }

  // --- Display wake on controller activity (§8, Annexe A) ------------------

  DateTime _lastWake = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> wakeDisplay() async {
    final now = DateTime.now();
    if (now.difference(_lastWake) < const Duration(seconds: 5)) return;
    _lastWake = now;
    try {
      await _compositor.wakeDisplay();
    } catch (_) {}
  }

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
          _reportError('Could not show the launcher at startup: $error');
          return;
        }
        await Future<void>.delayed(retryEvery);
      }
    }
  }

  // --- Crash recovery (§6.13) ---------------------------------------------

  Future<void> recoverOrphans() async {
    PausedSessionRecord? record;
    try {
      record = await _pausedStore.read();
    } catch (e) {
      _reportError('Invalid paused session record: $e');
      return;
    }
    if (record == null) return;
    Log.lifecycle.info(
      'paused session record found: pid=${record.pid} pgid=${record.pgid} tree=${record.tree}',
    );

    bool alive;
    try {
      alive = _process.groupAlive(record.pgid, tree: record.tree);
    } catch (error) {
      _reportError('Could not inspect paused session group: $error');
      return;
    }
    if (!alive) {
      Log.lifecycle.info(
        'recovery: group ${record.pgid} is gone, clearing the record',
      );
      try {
        await _clearPersisted();
      } catch (e) {
        _reportError('Could not clear stale paused session: $e');
      }
      return;
    }

    final identity = _process is ProcessIdentityPort
        ? (_process as ProcessIdentityPort).identityMatches(record)
        : _process.pidInGroup(record.pid, record.pgid, tree: record.tree);
    if (!identity) {
      _reportError(
        'Paused session identity no longer matches; no signal was sent.',
      );
      return;
    }

    Log.lifecycle.info('recovery: resuming frozen group ${record.pgid}');
    bool continued;
    try {
      continued = _process.continueGroup(record.pgid, tree: record.tree);
    } catch (error) {
      _reportError(
        'Could not resume recovered process group (${record.pgid}): $error',
      );
      continued = false;
    }
    if (continued) {
      try {
        await _clearPersisted();
      } catch (e) {
        _reportError('Recovered process but could not clear its record: $e');
      }
      _reportError(
        'Recovered and resumed frozen process group (${record.pgid}).',
      );
    } else {
      _reportError(
        'Could not resume recovered process group (${record.pgid}).',
      );
    }
    try {
      await _returnToLauncher();
    } catch (e) {
      _reportError('Could not return to launcher after recovery: $e');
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
    try {
      if (!_process.stopGroup(inst.pgid, tree: inst.tree)) {
        failure = 'could not stop process group';
      } else if (!_process.groupAlive(inst.pgid, tree: inst.tree)) {
        failure = 'application exited while pausing';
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
      _reportError('Could not clear paused session: $error');
    }
    await _failActive(inst, failure);
    return false;
  }

  Future<void> _restoreInputAfterGuideFailure(
    AppInstance inst, {
    String? reason,
  }) async {
    if (reason != null) _reportError(reason);
    // A presentation error is not an application error. Try to restore the
    // previous foreground state, but keep a paused app if releasing the grab
    // is not acknowledged: that is safer than a running app with lost input.
    if (!identical(_active, inst)) {
      try {
        await _releaseInputIsolation();
      } catch (error) {
        _reportError(
          'Could not restore input after stale Guide operation: $error',
        );
      }
      return;
    }
    if (inst.state == LifecycleState.paused) {
      try {
        _emit(inst, LifecycleState.resuming);
        if (!_process.continueGroup(inst.pgid, tree: inst.tree) ||
            !_process.groupAlive(inst.pgid, tree: inst.tree)) {
          throw StateError('could not resume application after Guide error');
        }
        await _compositor.showApplication(inst.conId);
        await _clearPersisted();
        _emit(inst, LifecycleState.running);
      } catch (error) {
        _reportError('Could not restore application after Guide error: $error');
        if (identical(_active, inst)) {
          await _failActive(inst, 'application could not be restored safely');
          return;
        }
      }
    }
    if (inst.state == LifecycleState.running) {
      try {
        await _releaseInputIsolation();
      } catch (error) {
        _reportError('Could not restore input after Guide error: $error');
      }
    }
    _guideState = GuideSessionState.error;
    _publishGuideState(inst);
    _signalCtrl.add(ControllerSignal.error);
  }

  // --- Helpers -------------------------------------------------------------

  Future<void> _returnToLauncher() => _compositor.showLauncher();

  Future<void> _failActive(AppInstance inst, String reason) async {
    Log.lifecycle.severe('"${inst.id}" failed: $reason');
    _reportError(reason);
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

  /// Shared end-of-session cleanup. Every step is independently guarded so a
  /// failure never skips the next one; input isolation is always released
  /// (when requested) and [_active] always reset by [_finalize].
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
    if (hideGuide) {
      try {
        await _guideWindow?.hide();
      } catch (e) {
        _reportError('Could not hide Guide menu$suffix: $e');
      }
    }
    if (terminate) {
      try {
        await _process.terminateGroup(
          inst.pgid,
          _options.closeTimeout,
          tree: inst.tree,
        );
      } catch (e) {
        _reportError('$terminateLabel: $e');
      }
    }
    if (clearPersisted) {
      try {
        await _clearPersisted();
      } catch (e) {
        _reportError('Could not clear paused session$suffix: $e');
      }
    }
    try {
      await _returnToLauncher();
    } catch (e) {
      _reportError('Could not return to launcher$suffix: $e');
    }
    if (releaseIsolation) {
      try {
        await _releaseInputIsolation();
      } catch (e) {
        _reportError('Could not release input$suffix: $e');
      }
    }
    if (markStopped && inst.state.canTransitionTo(LifecycleState.stopped)) {
      _emit(inst, LifecycleState.stopped);
    }
    _finalize(inst);
    Log.lifecycle.info('teardown "${inst.id}" done');
    _signalCtrl.add(signal);
  }

  void _emit(AppInstance inst, LifecycleState to) {
    final from = inst.state;
    inst.transitionTo(to);
    Log.lifecycle.info(
      '"${inst.id}" ${from.name} -> ${to.name} (pid=${inst.pid})',
    );
    _stateCtrl.add(inst.state);
  }

  void _publishGuideState(AppInstance inst) => _stateCtrl.add(inst.state);

  void _finalize(AppInstance inst) {
    if (identical(_active, inst)) {
      _active = null;
      _quickMenuOpen = false;
      _veil = false;
      _setForeground(false);
      _windowCompleter = null;
      _windowCompleterOwner = null;
      _guideState = GuideSessionState.closed;
    }
  }

  Future<bool> _persistPaused(AppInstance inst) async {
    try {
      await _pausedStore.write(
        PausedSessionRecord(
          pid: inst.pid,
          pgid: inst.pgid,
          startTimeTicks: inst.startTimeTicks,
          tree: inst.tree,
        ),
      );
      return true;
    } catch (e) {
      await _failActive(inst, 'paused session could not be persisted: $e');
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
        _reportError('Guide operation failed while disposing: $error');
      }
    }
    await _windowSub?.cancel();
    try {
      await _guideWindow?.hide();
    } catch (error) {
      _reportError('Could not hide Guide menu while disposing: $error');
    }
    if (_guide.held) {
      try {
        await _releaseInputIsolation();
      } catch (error) {
        _reportError('Could not release input while disposing: $error');
      }
    }
    await _compositor.close();
    await _stateCtrl.close();
    await _signalCtrl.close();
    await _errorCtrl.close();
  }
}
