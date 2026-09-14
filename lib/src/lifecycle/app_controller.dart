// Layer 4 — AppController: the lifecycle source of truth (§6).
//
// Orchestrates the whole "launch → correlate window → run → pause/resume →
// close" flow, driving Sway over IPC and signalling process groups. The UI and
// the input layer talk only to this controller; they never touch Sway or FFI
// directly. Enforces "one active application at a time" (§6.10).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/process_launcher.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';

enum ControllerSignal { home, pausedOverlay, launching, error }

class AppController {
  AppController({
    required SwayCommandClient sway,
    required SwayEventClient events,
    required Settings settings,
    ProcessLauncher? launcher,
  })  : _sway = sway,
        _events = events,
        _settings = settings,
        _launcher = launcher ?? ProcessLauncher() {
    _windowSub = _events.onWindow.listen(_onWindowEvent);
  }

  final SwayCommandClient _sway;
  final SwayEventClient _events;
  Settings _settings;
  final ProcessLauncher _launcher;

  StreamSubscription<SwayWindowEvent>? _windowSub;
  Completer<Map<String, dynamic>>? _windowCompleter;

  AppInstance? _active;
  AppInstance? get active => _active;
  bool get hasActive => _active != null;
  LifecycleState get state => _active?.state ?? LifecycleState.stopped;

  final _stateCtrl = StreamController<LifecycleState>.broadcast();
  final _signalCtrl = StreamController<ControllerSignal>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();

  Stream<LifecycleState> get onState => _stateCtrl.stream;
  Stream<ControllerSignal> get onSignal => _signalCtrl.stream;
  Stream<String> get onError => _errorCtrl.stream;

  /// Met à jour la configuration en direct sans redémarrer le contrôleur IPC.
  void updateSettings(Settings next) {
    _settings = next;
  }

  // --- Launch (§6.5) -------------------------------------------------------

  Future<void> launch(CatalogApplication entry) async {
    if (_active != null) {
      _errorCtrl.add('An application is already active; ignoring launch.');
      return;
    }
    _signalCtrl.add(ControllerSignal.launching);

    late AppInstance inst;
    try {
      final res = await _launcher.launch(entry);
      inst = AppInstance(
        entry: entry,
        process: res.process,
        pid: res.pid,
        pgid: res.pgid,
        workspace: _settings.appWorkspace,
        state: LifecycleState.starting,
      );
    } catch (e) {
      _errorCtrl.add('Failed to spawn "${entry.title}": $e');
      _signalCtrl.add(ControllerSignal.home);
      return;
    }

    _active = inst;
    _emit(inst, LifecycleState.starting);
    _watchExit(inst);

    final node = await _awaitWindow(inst, _settings.launchTimeout);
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

    // Batch IPC atomique : Déplacement + Plein écran + Bascule Workspace + Focus
    final commands = <String>[
      '[con_id=$con] move to workspace number ${inst.workspace}',
      if (entry.launchSpec.fullscreen) '[con_id=$con] fullscreen enable',
      'workspace number ${inst.workspace}',
      '[con_id=$con] focus',
    ];
    await _sway.runCommand(commands.join('; '));

    _emit(inst, LifecycleState.running);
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
      final node = SwayTree.findByPids(tree, {inst.pid});
      if (node != null) {
        _windowCompleter = null;
        return node;
      }
    } catch (_) {}

    while (DateTime.now().isBefore(deadline)) {
      if (inst.state == LifecycleState.failed) break;
      if (!_launcher.groupAlive(inst.pgid)) break;

      // Résolu immédiatement dès l'émission de l'événement Sway
      if (_windowCompleter != null && _windowCompleter!.isCompleted) {
        final node = await _windowCompleter!.future;
        _windowCompleter = null;
        return node;
      }

      await Future<void>.delayed(const Duration(milliseconds: 150));

      final pids = _groupPids(inst.pgid)..add(inst.pid);
      try {
        final tree = await _sway.getTree();
        final node = SwayTree.findByPids(tree, pids);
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
    _emit(inst, LifecycleState.failed);
    _errorCtrl.add('Launch of "${inst.entry.title}" failed: $reason');
    await _launcher.terminateGroup(inst.pgid, _settings.closeTimeout);
    await _returnToLauncher();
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
    _launcher.stop(inst.pgid);
    await _persistPaused(inst);
    await _returnToLauncher();
    _emit(inst, LifecycleState.paused);
    _signalCtrl.add(ControllerSignal.pausedOverlay);
  }

  Future<void> resume() async {
    final inst = _active;
    if (inst == null || inst.state != LifecycleState.paused) return;

    _emit(inst, LifecycleState.resuming);
    _launcher.cont(inst.pgid);

    final con = inst.conId;
    final commands = [
      'workspace number ${inst.workspace}',
      if (con != null) '[con_id=$con] focus',
    ];
    await _sway.runCommand(commands.join('; '));

    await _clearPersisted();
    _emit(inst, LifecycleState.running);
  }

  // --- Close (§6.9) --------------------------------------------------------

  Future<void> closeActive() async {
    final inst = _active;
    if (inst == null) return;

    if (inst.state == LifecycleState.paused) {
      _launcher.cont(inst.pgid);
    }
    _emit(inst, LifecycleState.stopping);
    await _launcher.terminateGroup(inst.pgid, _settings.closeTimeout);
    await _clearPersisted();
    await _returnToLauncher();
    _finalize(inst);
    _signalCtrl.add(ControllerSignal.home);
  }

  // --- Natural termination / crash watching (§6.9) -------------------------

  void _watchExit(AppInstance inst) {
    inst.process.exitCode.then((_) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (_launcher.groupAlive(inst.pgid) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }

      if (_active != inst) return;
      if (inst.state != LifecycleState.running &&
          inst.state != LifecycleState.paused) {
        return;
      }

      _emit(inst, LifecycleState.stopped);
      await _clearPersisted();
      await _returnToLauncher();
      _finalize(inst);
      _signalCtrl.add(ControllerSignal.home);
    });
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
      if (winPid == inst.pid || _isPidInGroup(winPid, inst.pgid)) {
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
    final file = _stateFile;
    if (!file.existsSync()) return;
    try {
      final content = await file.readAsString();
      final data = jsonDecode(content) as Map<String, dynamic>;
      final pgid = data['pgid'] as int?;
      if (pgid != null && _launcher.groupAlive(pgid)) {
        _launcher.cont(pgid);
        _errorCtrl.add('Recovered and resumed frozen process group ($pgid).');
      }
    } catch (_) {
    } finally {
      await _clearPersisted();
      await _returnToLauncher();
    }
  }

  // --- Helpers -------------------------------------------------------------

  Future<void> _returnToLauncher() async {
    await _sway.runCommand(
      'workspace number ${_settings.launcherWorkspace}; '
      '[app_id=${_settings.launcherAppId}] focus',
    );
  }

  void _emit(AppInstance inst, LifecycleState to) {
    inst.transitionTo(to);
    _stateCtrl.add(inst.state);
  }

  void _finalize(AppInstance inst) {
    if (identical(_active, inst)) _active = null;
  }

  static String? _classOf(Map<String, dynamic> node) {
    final wp = node['window_properties'];
    return wp is Map ? wp['class'] as String? : null;
  }

  static bool _isPidInGroup(int? pid, int targetPgid) {
    if (pid == null) return false;
    try {
      final stat = File('/proc/$pid/stat').readAsStringSync();
      final close = stat.lastIndexOf(')');
      if (close < 0) return false;
      final fields = stat.substring(close + 2).split(' ');
      return int.tryParse(fields[2]) == targetPgid;
    } catch (_) {
      return false;
    }
  }

  static Set<int> _groupPids(int pgid) {
    final pids = <int>{};
    final proc = Directory('/proc');
    if (!proc.existsSync()) return pids;

    for (final ent in proc.listSync()) {
      final base = ent.path.split('/').last;
      final pid = int.tryParse(base);
      if (pid == null) continue;
      if (_isPidInGroup(pid, pgid)) {
        pids.add(pid);
      }
    }
    return pids;
  }

  File get _stateFile {
    final env = Platform.environment;
    final run = env['XDG_RUNTIME_DIR'] ?? '/tmp';
    return File('$run/switch-launcher/active.json');
  }

  Future<void> _persistPaused(AppInstance inst) async {
    final f = _stateFile;
    await f.parent.create(recursive: true);
    await f.writeAsString(
      jsonEncode(inst.toJson()),
      flush: true,
    );
  }

  Future<void> _clearPersisted() async {
    final f = _stateFile;
    if (await f.exists()) await f.delete();
  }

  Future<void> dispose() async {
    await _windowSub?.cancel();
    await _stateCtrl.close();
    await _signalCtrl.close();
    await _errorCtrl.close();
  }
}
