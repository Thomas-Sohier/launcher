// Layer 4 — AppController: the lifecycle source of truth (§6).
//
// Orchestrates the whole "launch → correlate window → run → pause/resume →
// close" flow, driving Sway over IPC and signalling process groups. The UI and
// the input layer talk only to this controller; they never touch Sway or FFI
// directly. Enforces "one active application at a time" (§6.10).

import 'dart:async';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/file_paused_session_store.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/process_launcher.dart';

enum ControllerSignal { home, pausedOverlay, launching, error }

class AppController {
  AppController({
    required SwayPort sway,
    required LifecycleOptions options,
    ProcessPort? process,
    PausedSessionStore? pausedStore,
  })  : _sway = sway,
        _options = options,
        _process = process ?? ProcessLauncher(),
        _pausedStore = pausedStore ?? FilePausedSessionStore() {
    _windowSub = _sway.onWindow.listen(_onWindowEvent);
  }

  final SwayPort _sway;
  LifecycleOptions _options;
  final ProcessPort _process;
  final PausedSessionStore _pausedStore;

  StreamSubscription<SwayWindowEvent>? _windowSub;
  Completer<Map<String, dynamic>>? _windowCompleter;

  AppInstance? _active;
  AppInstance? get active => _active;
  bool get hasActive => _active != null;
  LifecycleState get state => _active?.state ?? LifecycleState.stopped;

  LifecycleSnapshot get snapshot {
    final instance = _active;
    return instance == null
        ? const LifecycleSnapshot(
            state: LifecycleState.stopped, applicationId: '', title: '')
        : LifecycleSnapshot(
            state: instance.state,
            applicationId: instance.id,
            title: instance.entry.title,
            pid: instance.pid,
            pgid: instance.pgid,
            conId: instance.conId,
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
    if (_active != null || _launchReserved) {
      _errorCtrl.add('An application is already active; ignoring launch.');
      return;
    }
    // Réserver avant le premier await : deux pressions A ne peuvent pas
    // créer deux sessions concurrentes.
    _launchReserved = true;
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
        workspace: _options.appWorkspace,
        state: LifecycleState.starting,
      );
    } catch (e) {
      _launchReserved = false;
      _errorCtrl.add('Failed to spawn "${entry.title}": $e');
      _signalCtrl.add(ControllerSignal.home);
      return;
    }

    _active = inst;
    _emit(inst, LifecycleState.starting);
    _watchExit(inst);

    try {
      final node = await _awaitWindow(inst, _options.launchTimeout);
      // closeActive() may have completed while Sway was being polled.
      if (!identical(_active, inst)) return;
      if (node == null) {
        await _failStartup(inst, 'no window appeared within timeout');
        return;
      }

      final con = node['id'] as int?;
      if (con == null) {
        await _failStartup(inst, 'window has no con_id');
        return;
      }

      inst.attachWindow(
        conId: con,
        appId: node['app_id'] as String?,
        windowClass: _classOf(node),
      );

      // Batch IPC atomique : Déplacement + Plein écran + Workspace + Focus
      final commands = <String>[
        '[con_id=$con] move to workspace number ${inst.workspace}',
        if (entry.launchSpec.fullscreen) '[con_id=$con] fullscreen enable',
        'workspace number ${inst.workspace}',
        '[con_id=$con] focus',
      ];
      await _requireSwayCommand(commands.join('; '));

      _emit(inst, LifecycleState.running);
    } catch (e) {
      if (identical(_active, inst)) {
        await _failStartup(inst, 'lifecycle setup failed: $e');
      }
    } finally {
      _launchReserved = false;
    }
  }

  /// Détecte l'apparition de la fenêtre de façon événementielle avec repli sur polling.
  Future<Map<String, dynamic>?> _awaitWindow(
    AppInstance inst,
    Duration timeout,
  ) async {
    _windowCompleter = Completer<Map<String, dynamic>>();
    final deadline = DateTime.now().add(timeout);

    // Vérification initiale immédiate dans l'arbre Sway
    try {
      final tree = await _sway.getTree();
      final node = _sway.findWindowByPids(tree, {inst.pid});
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
      if (!_process.groupAlive(inst.pgid)) {
        break;
      }

      // Résolu immédiatement dès l'émission de l'événement Sway
      if (_windowCompleter != null && _windowCompleter!.isCompleted) {
        final node = await _windowCompleter!.future;
        _windowCompleter = null;
        return node;
      }

      await Future<void>.delayed(const Duration(milliseconds: 150));

      final pids = _process.groupPids(inst.pgid)..add(inst.pid);
      try {
        final tree = await _sway.getTree();
        final node = _sway.findWindowByPids(tree, pids);
        if (node != null) {
          _windowCompleter = null;
          return node;
        }
      } catch (e) {
        _errorCtrl.add('get_tree check failed during startup: $e');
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
      await _process.terminateGroup(inst.pgid, _options.closeTimeout);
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

  // --- Guide button dispatch (§6.11, §6.12) --------------------------------

  Future<void> handleGuide() async {
    final inst = _active;
    if (inst == null || inst.state.isTransitioning) return;

    switch (inst.entry.launchSpec.guideAction) {
      case GuideAction.pauseMenu:
        if (inst.isPausable && inst.state == LifecycleState.running) {
          await pause();
        } else {
          await _returnToLauncher();
          _signalCtrl.add(ControllerSignal.home);
        }
        break;
      case GuideAction.background:
        await _returnToLauncher();
        _signalCtrl.add(ControllerSignal.home);
        break;
      case GuideAction.disconnect:
      case GuideAction.close:
        await closeActive();
        break;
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
      stopped = _process.stopGroup(inst.pgid);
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
      aliveAfterStop = _process.groupAlive(inst.pgid);
    } catch (error) {
      await _failActive(
          inst, 'could not inspect application while pausing: $error');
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

  Future<void> resume() async {
    final inst = _active;
    if (inst == null || inst.state != LifecycleState.paused) return;

    _emit(inst, LifecycleState.resuming);
    bool continued;
    try {
      continued = _process.continueGroup(inst.pgid);
    } catch (error) {
      await _failActive(inst, 'could not resume process group: $error');
      return;
    }
    if (!continued) {
      await _failActive(inst, 'could not resume process group');
      return;
    }
    bool aliveAfterResume;
    try {
      aliveAfterResume = _process.groupAlive(inst.pgid);
    } catch (error) {
      await _failActive(
          inst, 'could not inspect application while resuming: $error');
      return;
    }
    if (!aliveAfterResume) {
      await _failActive(inst, 'application exited while resuming');
      return;
    }

    try {
      final con = inst.conId;
      final commands = [
        'workspace number ${inst.workspace}',
        if (con != null) '[con_id=$con] focus',
      ];
      await _requireSwayCommand(commands.join('; '));

      await _clearPersisted();
      _emit(inst, LifecycleState.running);
      _signalCtrl.add(ControllerSignal.home);
    } catch (e) {
      await _failActive(inst, 'could not focus resumed application: $e');
    }
  }

  // --- Close (§6.9) --------------------------------------------------------

  Future<void> closeActive() async {
    final inst = _active;
    if (inst == null || inst.state.isTransitioning) return;
    if (inst.state != LifecycleState.starting &&
        inst.state != LifecycleState.running &&
        inst.state != LifecycleState.paused) {
      return;
    }

    if (inst.state == LifecycleState.paused) {
      bool continued;
      try {
        continued = _process.continueGroup(inst.pgid);
      } catch (error) {
        await _failActive(
            inst, 'could not resume process group for close: $error');
        return;
      }
      if (!continued) {
        await _failActive(inst, 'could not resume process group for close');
        return;
      }
    }
    _emit(inst, LifecycleState.stopping);
    try {
      await _process.terminateGroup(inst.pgid, _options.closeTimeout);
      await _clearPersisted();
      await _returnToLauncher();
    } catch (e) {
      await _failActive(inst, 'could not close application: $e');
      return;
    }
    if (inst.state.canTransitionTo(LifecycleState.stopped)) {
      _emit(inst, LifecycleState.stopped);
    }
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
      while (!_disposed && _process.groupAlive(inst.pgid)) {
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
        await _returnToLauncher();
      } catch (e) {
        _errorCtrl.add('Could not return to launcher after exit: $e');
      }
      _finalize(inst);
      _signalCtrl.add(ControllerSignal.home);
    } catch (error, stackTrace) {
      _handleProcessExitError(inst, error, stackTrace);
    }
  }

  void _handleProcessExitError(
      AppInstance inst, Object error, StackTrace stackTrace) {
    if (_disposed || !identical(_active, inst)) return;
    _errorCtrl.add('Could not observe process ${inst.pid}: $error');
    // A failed exit future is not proof that descendants stopped. Keep the
    // same group-based policy and let the normal watcher resolve it.
    if (!_process.groupAlive(inst.pgid) && inst.state.isActive) {
      if (inst.state.canTransitionTo(LifecycleState.stopped)) {
        _emit(inst, LifecycleState.stopped);
      }
      _finalize(inst);
      _signalCtrl.add(ControllerSignal.error);
    }
  }

  void _onWindowEvent(SwayWindowEvent e) {
    final inst = _active;

    // Détection événementielle de la nouvelle fenêtre pendant le démarrage
    if (_windowCompleter != null &&
        !_windowCompleter!.isCompleted &&
        inst != null &&
        (e.change == 'new' || e.change == 'focus')) {
      final container = e.container;
      final winPid = container['pid'] as int?;
      if (winPid != null &&
          (winPid == inst.pid || _process.pidInGroup(winPid, inst.pgid))) {
        _windowCompleter!.complete(container);
      }
    }

    if (inst == null || inst.conId == null) return;
    if (e.change == 'close' && e.conId == inst.conId) {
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
      final ok = await _sway.runCommand('output * dpms on');
      if (!ok) await _sway.runCommand('output * power on');
    } catch (_) {}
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
      alive = _process.groupAlive(record.pgid);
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
        : _process.pidInGroup(record.pid, record.pgid);
    if (!identity) {
      _errorCtrl.add(
          'Paused session identity no longer matches; no signal was sent.');
      return;
    }

    bool continued;
    try {
      continued = _process.continueGroup(record.pgid);
    } catch (error) {
      _errorCtrl.add(
          'Could not resume recovered process group (${record.pgid}): $error');
      continued = false;
    }
    if (continued) {
      try {
        await _clearPersisted();
      } catch (e) {
        _errorCtrl.add('Recovered process but could not clear its record: $e');
      }
      _errorCtrl
          .add('Recovered and resumed frozen process group (${record.pgid}).');
    } else {
      _errorCtrl
          .add('Could not resume recovered process group (${record.pgid}).');
    }
    try {
      await _returnToLauncher();
    } catch (e) {
      _errorCtrl.add('Could not return to launcher after recovery: $e');
    }
  }

  // --- Helpers -------------------------------------------------------------

  Future<void> _requireSwayCommand(String command) async {
    if (!await _sway.runCommand(command)) {
      throw StateError('Sway command failed: $command');
    }
  }

  Future<void> _returnToLauncher() => _requireSwayCommand(
        'workspace number ${_options.launcherWorkspace}; '
        '[app_id=${_options.launcherAppId}] focus',
      );

  Future<void> _failActive(AppInstance inst, String reason) async {
    _errorCtrl.add(reason);
    if (inst.state.canTransitionTo(LifecycleState.failed)) {
      _emit(inst, LifecycleState.failed);
    }
    try {
      await _process.terminateGroup(inst.pgid, _options.closeTimeout);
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

  void _finalize(AppInstance inst) {
    if (identical(_active, inst)) {
      _active = null;
      _windowCompleter = null;
    }
  }

  static String? _classOf(Map<String, dynamic> node) {
    final wp = node['window_properties'];
    return wp is Map ? wp['class'] as String? : null;
  }

  Future<bool> _persistPaused(AppInstance inst) async {
    try {
      await _pausedStore.write(PausedSessionRecord(
        pid: inst.pid,
        pgid: inst.pgid,
        startTimeTicks: inst.startTimeTicks,
      ));
      return true;
    } catch (e) {
      await _failActive(inst, 'paused session could not be persisted: $e');
      return false;
    }
  }

  Future<void> _clearPersisted() => _pausedStore.clear();

  Future<void> dispose() async {
    _disposed = true;
    await _windowSub?.cancel();
    await _sway.close();
    await _stateCtrl.close();
    await _signalCtrl.close();
    await _errorCtrl.close();
  }
}
