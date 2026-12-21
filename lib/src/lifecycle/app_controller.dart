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
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/process_launcher.dart';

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
       _inputIsolation = inputIsolation,
       _guideWindow = guideWindow {
    _windowSub = _compositor.onWindow.listen(_onWindowEvent);
  }

  final CompositorPort _compositor;
  LifecycleOptions _options;
  final ProcessPort _process;
  final PausedSessionStore _pausedStore;
  final InputIsolationService? _inputIsolation;
  final GuideWindowPort? _guideWindow;

  StreamSubscription<CompositorWindowEvent>? _windowSub;
  Completer<CompositorWindow>? _windowCompleter;

  AppInstance? _active;
  AppInstance? get active => _active;

  GuideSessionState _guideState = GuideSessionState.closed;
  int _inputIsolationGeneration = 0;
  bool _inputIsolationHeld = false;
  Future<void>? _guideOperation;

  GuideSessionState get guideState => _guideState;
  bool get guideIsOpen => _guideState == GuideSessionState.open;
  bool get guideSessionActive =>
      _guideState == GuideSessionState.open ||
      _guideState == GuideSessionState.retained;
  bool get inputIsolationHeld => _inputIsolationHeld;
  bool get hasActive => _active != null;
  LifecycleState get state => _active?.state ?? LifecycleState.stopped;

  /// Launch requested, process not followed yet (Steam client starting).
  CatalogApplication? _pending;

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
                _inputIsolation?.isolationState ?? InputIsolationState.released,
            inputIsolationGeneration: _inputIsolationGeneration,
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

  Future<void> launch(CatalogApplication entry) async {
    if (_active != null || _launchReserved || _guideOperation != null) {
      _errorCtrl.add('An application is already active; ignoring launch.');
      return;
    }
    // Réserver avant le premier await : deux pressions A ne peuvent pas
    // créer deux sessions concurrentes.
    _launchReserved = true;
    _pending = entry;
    _veil = true;
    _stateCtrl.add(LifecycleState.stopped);
    _signalCtrl.add(ControllerSignal.launching);

    late AppInstance inst;
    try {
      final res = await _process.launch(entry);
      inst = AppInstance(
        entry: entry,
        process: res.process,
        pid: res.pid,
        pgid: res.pgid,
        startTimeTicks: res.startTimeTicks,
        tree: res.tree,
        state: LifecycleState.starting,
      );
    } on ProcessLaunchException catch (e) {
      _launchReserved = false;
      _clearPending();
      _errorCtrl.add(e.message);
      _signalCtrl.add(ControllerSignal.home);
      return;
    } catch (e) {
      _launchReserved = false;
      _clearPending();
      _errorCtrl.add('Failed to spawn "${entry.title}": $e');
      _signalCtrl.add(ControllerSignal.home);
      return;
    }

    _active = inst;
    _pending = null;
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
        await _failStartup(inst, 'no window appeared within timeout');
        return;
      }

      inst.attachWindow(
        conId: node.id,
        appId: node.appId,
        windowClass: node.windowClass,
      );

      await _compositor.presentApplication(
        node.id,
        fullscreen: entry.launchSpec.fullscreen,
      );

      _emit(inst, LifecycleState.running);
      _setForeground(true);
    } catch (e) {
      if (identical(_active, inst)) {
        await _failStartup(inst, 'lifecycle setup failed: $e');
      }
    } finally {
      _launchReserved = false;
    }
  }

  /// Détecte l'apparition de la fenêtre de façon événementielle avec repli sur polling.
  Future<CompositorWindow?> _awaitWindow(
    AppInstance inst,
    Duration timeout,
  ) async {
    _windowCompleter = Completer<CompositorWindow>();
    final deadline = DateTime.now().add(timeout);

    // Vérification initiale immédiate dans le compositeur
    try {
      final node = await _compositor.findWindow({inst.pid});
      if (node != null) {
        _windowCompleter = null;
        return node;
      }
    } catch (_) {}

    while (DateTime.now().isBefore(deadline)) {
      if (_disposed ||
          !identical(_active, inst) ||
          inst.state == LifecycleState.failed) {
        break;
      }
      if (!_process.groupAlive(inst.pgid, tree: inst.tree)) {
        break;
      }

      // Résolu immédiatement dès l'émission de l'événement du compositeur
      if (_windowCompleter != null && _windowCompleter!.isCompleted) {
        final node = await _windowCompleter!.future;
        _windowCompleter = null;
        return node;
      }

      await Future<void>.delayed(const Duration(milliseconds: 150));

      final pids = _process.windowPids(inst.pgid, tree: inst.tree)
        ..add(inst.pid);
      try {
        final node = await _compositor.findWindow(pids);
        if (node != null) {
          _windowCompleter = null;
          return node;
        }
      } catch (e) {
        _errorCtrl.add('window lookup failed during startup: $e');
      }
    }

    _windowCompleter = null;
    return null;
  }

  Future<void> _failStartup(AppInstance inst, String reason) async {
    // A close or a newer session already owns the registry. Late startup
    // results must never transition that session or publish stale errors.
    if (!identical(_active, inst)) return;
    _emit(inst, LifecycleState.failed);
    _errorCtrl.add('Launch of "${inst.entry.title}" failed: $reason');
    try {
      await _process.terminateGroup(
        inst.pgid,
        _options.closeTimeout,
        tree: inst.tree,
      );
    } catch (e) {
      _errorCtrl.add('Could not terminate failed launch: $e');
    }
    try {
      await _returnToLauncher();
    } catch (e) {
      _errorCtrl.add('Could not return to launcher: $e');
    }
    _finalize(inst);
    _signalCtrl.add(ControllerSignal.error);
  }

  void _clearPending() {
    _pending = null;
    _veil = false;
    _stateCtrl.add(LifecycleState.stopped);
  }

  // --- Guide button dispatch (§6.11, §6.12) --------------------------------

  Future<void> handleGuide() async {
    final inst = _active;
    if (inst == null || inst.state.isTransitioning) return;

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
  Future<void> openGuideMenu() async {
    final current = _guideOperation;
    if (current != null) {
      await current;
      return;
    }
    final inst = _active;
    if (inst == null ||
        (inst.state != LifecycleState.running &&
            inst.state != LifecycleState.paused)) {
      return;
    }
    if (guideIsOpen) return;

    late final Future<void> operation;
    operation = _openGuideMenu(inst);
    _guideOperation = operation;
    try {
      await operation;
    } finally {
      if (identical(_guideOperation, operation)) _guideOperation = null;
    }
  }

  Future<void> _openGuideMenu(AppInstance inst) async {
    _veil = false;
    _guideState = GuideSessionState.acquiring;
    _publishGuideState(inst);
    if (!await _acquireInputIsolation()) {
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
    _signalCtrl.add(ControllerSignal.guideMenu);
  }

  /// Leaves the menu visible state but deliberately keeps the session and its
  /// input grab. Guide can open it again; no remote session is stopped here.
  Future<void> retainSessionAtLauncher() async {
    final inst = _active;
    if (inst == null || inst.state.isTransitioning) return;
    final current = _guideOperation;
    if (current != null) {
      await current;
      return;
    }
    late final Future<void> operation;
    operation = _retainSessionAtLauncher(inst);
    _guideOperation = operation;
    try {
      await operation;
    } finally {
      if (identical(_guideOperation, operation)) _guideOperation = null;
    }
  }

  Future<void> _retainSessionAtLauncher(AppInstance inst) async {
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
      _publishGuideState(inst);
      _signalCtrl.add(ControllerSignal.home);
    } catch (error) {
      _guideState = GuideSessionState.error;
      _publishGuideState(inst);
      _errorCtrl.add('Could not retain session at launcher: $error');
      _signalCtrl.add(ControllerSignal.error);
    }
  }

  // --- Quick menu (no pause) -----------------------------------------------

  bool _quickMenuOpen = false;
  bool get quickMenuOpen => _quickMenuOpen;

  /// Tells a backend that tunes its interception (InputPlumber) whether an
  /// application owns the screen. Backends without the notion ignore it.
  void _setForeground(bool foreground) {
    final Object? service = _inputIsolation;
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
        _guideOperation != null ||
        _guideState != GuideSessionState.closed ||
        _quickMenuOpen) {
      return false;
    }
    if (!await _acquireInputIsolation()) return false;
    try {
      await _guideWindow?.show();
    } catch (error) {
      _errorCtrl.add('Could not show quick menu: $error');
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
    return true;
  }

  Future<void> closeQuickMenu() async {
    if (!_quickMenuOpen) return;
    _quickMenuOpen = false;
    try {
      await _guideWindow?.hide();
    } catch (error) {
      _errorCtrl.add('Could not hide quick menu: $error');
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

    _emit(inst, LifecycleState.pausing);
    if (!await _persistPaused(inst)) return;
    bool stopped;
    try {
      stopped = _process.stopGroup(inst.pgid, tree: inst.tree);
    } catch (error) {
      await _failActive(inst, 'could not stop process group: $error');
      return;
    }
    if (!stopped) {
      await _pausedStore.clear();
      await _failActive(inst, 'could not stop process group');
      return;
    }
    bool aliveAfterStop;
    try {
      aliveAfterStop = _process.groupAlive(inst.pgid, tree: inst.tree);
    } catch (error) {
      await _failActive(
        inst,
        'could not inspect application while pausing: $error',
      );
      return;
    }
    if (!aliveAfterStop) {
      await _failActive(inst, 'application exited while pausing');
      return;
    }
    try {
      await _returnToLauncher();
      _emit(inst, LifecycleState.paused);
      _signalCtrl.add(ControllerSignal.pausedOverlay);
    } catch (e) {
      await _failActive(inst, 'could not return to launcher after pause: $e');
    }
  }

  Future<void> resume() => returnToSession();

  /// Returns focus to the application and releases input only after all Guide
  /// buttons/axes are neutral. For realtime clients this never sends SIGCONT
  /// (and, importantly, never sends SIGSTOP in the first place).
  Future<void> returnToSession() async {
    final current = _guideOperation;
    if (current != null) {
      await current;
      return;
    }
    final inst = _active;
    if (inst == null ||
        (inst.state != LifecycleState.paused &&
            !(inst.state == LifecycleState.running && guideSessionActive))) {
      return;
    }
    late final Future<void> operation;
    operation = _returnToSession(inst);
    _guideOperation = operation;
    try {
      await operation;
    } finally {
      if (identical(_guideOperation, operation)) _guideOperation = null;
    }
  }

  Future<void> _returnToSession(AppInstance inst) async {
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
      _signalCtrl.add(ControllerSignal.home);
    } catch (error) {
      if (!identical(_active, inst)) {
        try {
          await _releaseInputIsolation();
        } catch (_) {}
        return;
      }
      _errorCtrl.add('Could not return to application: $error');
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
    final current = _guideOperation;
    if (current != null) {
      await current;
      return;
    }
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
        _errorCtrl.add('Could not hide Guide menu before close: $error');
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
        _errorCtrl.add(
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

      _emit(inst, LifecycleState.stopped);
      try {
        await _clearPersisted();
      } catch (e) {
        _errorCtrl.add('Could not clear paused session after exit: $e');
      }
      try {
        await _guideWindow?.hide();
      } catch (e) {
        _errorCtrl.add('Could not hide Guide menu after exit: $e');
      }
      try {
        await _returnToLauncher();
      } catch (e) {
        _errorCtrl.add('Could not return to launcher after exit: $e');
      }
      try {
        await _releaseInputIsolation();
      } catch (e) {
        _errorCtrl.add('Could not release input after exit: $e');
      }
      _finalize(inst);
      _signalCtrl.add(ControllerSignal.home);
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
    _errorCtrl.add('Could not observe process ${inst.pid}: $error');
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
        (e.change == CompositorWindowChange.opened ||
            e.change == CompositorWindowChange.focused)) {
      final window = e.window;
      final winPid = window.pid;
      if (winPid != null &&
          (winPid == inst.pid ||
              _process
                  .windowPids(inst.pgid, tree: inst.tree)
                  .contains(winPid))) {
        _windowCompleter!.complete(window);
      }
    }

    if (inst == null || inst.conId == null) return;
    if (e.change == CompositorWindowChange.closed &&
        e.window.id == inst.conId) {
      inst.detachWindow();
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
        return;
      } on CompositorException catch (error) {
        if (_disposed) return;
        if (elapsed.elapsed >= timeout) {
          _errorCtrl.add('Could not show the launcher at startup: $error');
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
      _errorCtrl.add('Invalid paused session record: $e');
      return;
    }
    if (record == null) return;

    bool alive;
    try {
      alive = _process.groupAlive(record.pgid, tree: record.tree);
    } catch (error) {
      _errorCtrl.add('Could not inspect paused session group: $error');
      return;
    }
    if (!alive) {
      try {
        await _clearPersisted();
      } catch (e) {
        _errorCtrl.add('Could not clear stale paused session: $e');
      }
      return;
    }

    final identity = _process is ProcessIdentityPort
        ? (_process as ProcessIdentityPort).identityMatches(record)
        : _process.pidInGroup(record.pid, record.pgid, tree: record.tree);
    if (!identity) {
      _errorCtrl.add(
        'Paused session identity no longer matches; no signal was sent.',
      );
      return;
    }

    bool continued;
    try {
      continued = _process.continueGroup(record.pgid, tree: record.tree);
    } catch (error) {
      _errorCtrl.add(
        'Could not resume recovered process group (${record.pgid}): $error',
      );
      continued = false;
    }
    if (continued) {
      try {
        await _clearPersisted();
      } catch (e) {
        _errorCtrl.add('Recovered process but could not clear its record: $e');
      }
      _errorCtrl.add(
        'Recovered and resumed frozen process group (${record.pgid}).',
      );
    } else {
      _errorCtrl.add(
        'Could not resume recovered process group (${record.pgid}).',
      );
    }
    try {
      await _returnToLauncher();
    } catch (e) {
      _errorCtrl.add('Could not return to launcher after recovery: $e');
    }
  }

  // --- Guide hand-off helpers ----------------------------------------------

  Future<bool> _acquireInputIsolation() async {
    final service = _inputIsolation;
    if (service == null) return true;
    if (_inputIsolationHeld &&
        service.isolationState == InputIsolationState.acquired) {
      return true;
    }
    late final InputIsolationResult result;
    try {
      result = await service.acquireIsolation(
        requirements: const InputIsolationRequirements(),
        timeout: _options.isolationTimeout,
      );
    } catch (error) {
      _errorCtrl.add(
        'Guide menu was not opened: input isolation error: $error',
      );
      return false;
    }
    if (!result.acquired) {
      _errorCtrl.add(
        'Guide menu was not opened: input isolation failed (${result.code.name}).'
        '${result.message == null ? '' : ' ${result.message}'}',
      );
      return false;
    }
    _inputIsolationHeld = true;
    _inputIsolationGeneration = result.generation;
    return true;
  }

  Future<bool> _releaseInputIsolation() async {
    final service = _inputIsolation;
    if (service == null || !_inputIsolationHeld) return true;
    final result = await service.releaseIsolation(
      timeout: _options.isolationTimeout,
      generation: _inputIsolationGeneration,
    );
    if (!result.released) {
      _errorCtrl.add(
        'Input isolation remains active (${result.code.name}).'
        '${result.message == null ? '' : ' ${result.message}'}',
      );
      return false;
    }
    _inputIsolationHeld = false;
    _inputIsolationGeneration = result.generation;
    return true;
  }

  Future<bool> _pauseForGuide(AppInstance inst) async {
    _emit(inst, LifecycleState.pausing);
    if (!await _persistPaused(inst)) return false;
    try {
      if (!_process.stopGroup(inst.pgid, tree: inst.tree)) {
        throw StateError('could not stop process group');
      }
      if (!_process.groupAlive(inst.pgid, tree: inst.tree)) {
        throw StateError('application exited while pausing');
      }
      await _returnToLauncher();
      _emit(inst, LifecycleState.paused);
      return true;
    } catch (error) {
      await _failActive(inst, 'could not pause application for Guide: $error');
      return false;
    }
  }

  Future<void> _restoreInputAfterGuideFailure(
    AppInstance inst, {
    String? reason,
  }) async {
    if (reason != null) _errorCtrl.add(reason);
    // A presentation error is not an application error. Try to restore the
    // previous foreground state, but keep a paused app if releasing the grab
    // is not acknowledged: that is safer than a running app with lost input.
    if (!identical(_active, inst)) {
      try {
        await _releaseInputIsolation();
      } catch (error) {
        _errorCtrl.add(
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
        _errorCtrl.add(
          'Could not restore application after Guide error: $error',
        );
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
        _errorCtrl.add('Could not restore input after Guide error: $error');
      }
    }
    _guideState = GuideSessionState.error;
    _publishGuideState(inst);
    _signalCtrl.add(ControllerSignal.error);
  }

  // --- Helpers -------------------------------------------------------------

  Future<void> _returnToLauncher() => _compositor.showLauncher();

  Future<void> _failActive(AppInstance inst, String reason) async {
    _errorCtrl.add(reason);
    try {
      await _guideWindow?.hide();
    } catch (error) {
      _errorCtrl.add(
        'Could not hide Guide menu after lifecycle failure: $error',
      );
    }
    if (inst.state.canTransitionTo(LifecycleState.failed)) {
      _emit(inst, LifecycleState.failed);
    }
    try {
      await _process.terminateGroup(
        inst.pgid,
        _options.closeTimeout,
        tree: inst.tree,
      );
    } catch (e) {
      _errorCtrl.add('Could not terminate application: $e');
    }
    try {
      await _clearPersisted();
    } catch (e) {
      _errorCtrl.add('Could not clear paused session: $e');
    }
    try {
      await _returnToLauncher();
    } catch (e) {
      _errorCtrl.add('Could not return to launcher: $e');
    }
    try {
      await _releaseInputIsolation();
    } catch (e) {
      _errorCtrl.add('Could not release input after lifecycle failure: $e');
    }
    if (inst.state.canTransitionTo(LifecycleState.stopped)) {
      _emit(inst, LifecycleState.stopped);
    }
    _finalize(inst);
    _signalCtrl.add(ControllerSignal.error);
  }

  void _emit(AppInstance inst, LifecycleState to) {
    inst.transitionTo(to);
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
    _disposed = true;
    final guideOperation = _guideOperation;
    if (guideOperation != null) {
      try {
        await guideOperation;
      } catch (error) {
        _errorCtrl.add('Guide operation failed while disposing: $error');
      }
    }
    await _windowSub?.cancel();
    try {
      await _guideWindow?.hide();
    } catch (error) {
      _errorCtrl.add('Could not hide Guide menu while disposing: $error');
    }
    if (_inputIsolationHeld) {
      try {
        await _releaseInputIsolation();
      } catch (error) {
        _errorCtrl.add('Could not release input while disposing: $error');
      }
    }
    await _compositor.close();
    await _stateCtrl.close();
    await _signalCtrl.close();
    await _errorCtrl.close();
  }
}
