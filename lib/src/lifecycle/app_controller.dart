// Layer 4 — AppController: the lifecycle source of truth (§6).
//
// Orchestrates the whole "launch → correlate window → run → pause/resume →
// close" flow, driving Sway over IPC and signalling process groups. The UI and
// the input layer talk only to this controller; they never touch Sway or FFI
// directly. Enforces "one active application at a time" (§6.10).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../config/config_model.dart';
import '../sway/sway_ipc.dart';
import 'app_instance.dart';
import 'lifecycle_state.dart';
import 'process_launcher.dart';

/// High-level UI intent emitted by the controller so the shell can react
/// (show the pause overlay, return to the home grid, surface an error).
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
    _events.onWindow.listen(_onWindowEvent);
  }

  final SwayCommandClient _sway;
  final SwayEventClient _events;
  final Settings _settings;
  final ProcessLauncher _launcher;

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

  // --- Launch (§6.5) -------------------------------------------------------

  Future<void> launch(MenuEntry entry) async {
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

    inst
      ..conId = node['id'] as int?
      ..appId = node['app_id'] as String?
      ..windowClass = _classOf(node);

    final con = inst.conId;
    if (con == null) {
      await _failStartup(inst, 'window has no con_id');
      return;
    }

    // Place, fullscreen, focus (§6.5 steps 7-10).
    await _sway.runCommand('[con_id=$con] move to workspace number '
        '${inst.workspace}');
    if (entry.fullscreen) {
      await _sway.runCommand('[con_id=$con] fullscreen enable');
    }
    await _sway.runCommand('workspace number ${inst.workspace}');
    await _sway.runCommand('[con_id=$con] focus');

    _emit(inst, LifecycleState.running);
  }

  /// Polls the Sway tree until a window whose PID is in the launched process
  /// group appears, or the timeout elapses (§6.4, §6.6).
  Future<Map<String, dynamic>?> _awaitWindow(
    AppInstance inst,
    Duration timeout,
  ) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (inst.state == LifecycleState.failed) return null;
      // If the process died during startup, bail early.
      if (!_launcher.groupAlive(inst.pgid)) return null;

      final pids = _groupPids(inst.pgid)..add(inst.pid);
      try {
        final tree = await _sway.getTree();
        final node = SwayTree.findByPids(tree, pids);
        if (node != null) return node;
      } catch (e) {
        _errorCtrl.add('get_tree failed during startup: $e');
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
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
    if (inst == null) return; // no active app → nothing (§6.12)
    if (inst.state.isTransitioning) return; // ignore during transitions

    switch (inst.entry.guideAction) {
      case GuideAction.pauseMenu:
        if (inst.isPausable && inst.state == LifecycleState.running) {
          await pause();
        } else {
          // realtime/background must not be SIGSTOPped (§6.12): just surface
          // the menu without suspending.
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
    _launcher.stop(inst.pgid); // SIGSTOP the whole group
    await _persistPaused(inst);
    await _returnToLauncher();
    _emit(inst, LifecycleState.paused);
    _signalCtrl.add(ControllerSignal.pausedOverlay);
  }

  Future<void> resume() async {
    final inst = _active;
    if (inst == null || inst.state != LifecycleState.paused) return;

    _emit(inst, LifecycleState.resuming);
    _launcher.cont(inst.pgid); // SIGCONT
    final con = inst.conId;
    await _sway.runCommand('workspace number ${inst.workspace}');
    if (con != null) await _sway.runCommand('[con_id=$con] focus');
    await _clearPersisted();
    _emit(inst, LifecycleState.running);
  }

  // --- Close (§6.9) --------------------------------------------------------

  Future<void> closeActive() async {
    final inst = _active;
    if (inst == null) return;
    // A paused app must be resumed (SIGCONT) before it can handle SIGTERM.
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
      // Leader gone ≠ app gone: keep it active while the group has members.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (_launcher.groupAlive(inst.pgid) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      if (_active != inst) return; // already handled by close/fail
      // Only the "was running/paused, now gone" case is a natural exit. If we
      // are still in startup or already finishing, the launch/close path owns
      // the transition (avoids an illegal FSM edge like starting→stopped).
      if (inst.state != LifecycleState.running &&
          inst.state != LifecycleState.paused) {
        return;
      }
      // Natural exit or crash → return control to the launcher.
      _emit(inst, LifecycleState.stopped);
      await _clearPersisted();
      await _returnToLauncher();
      _finalize(inst);
      _signalCtrl.add(ControllerSignal.home);
    });
  }

  void _onWindowEvent(SwayWindowEvent e) {
    final inst = _active;
    if (inst == null || inst.conId == null) return;
    // Window closing is a hint, not proof of process exit (§6.9). We let the
    // process/group watcher decide; here we only clear a stale con reference.
    if (e.change == 'close' && e.conId == inst.conId) {
      inst.conId = null;
    }
  }

  // --- Display wake on controller activity (§8, Annexe A) ------------------

  DateTime _lastWake = DateTime.fromMillisecondsSinceEpoch(0);

  /// Forces the display back on. A gamepad emits no libinput events, so
  /// swayidle never sees controller activity and can leave the HDMI output
  /// asleep mid-session; the shell calls this on any input. Throttled so we
  /// don't spam Sway IPC while the user is actively playing.
  Future<void> wakeDisplay() async {
    final now = DateTime.now();
    if (now.difference(_lastWake) < const Duration(seconds: 5)) return;
    _lastWake = now;
    try {
      // Debian 12 ships Sway 1.7 (dpms). Sway ≥ 1.8 renamed it to `power`;
      // fall back to that if dpms is rejected (Annexe A note).
      final ok = await _sway.runCommand('output * dpms on');
      if (!ok) await _sway.runCommand('output * power on');
    } catch (_) {
      // Best-effort: never let a wake attempt break input handling.
    }
  }

  // --- Crash recovery (§6.13) ---------------------------------------------

  /// Called once at startup by the shell. If a previous launcher instance died
  /// while an app was paused, its process group is still SIGSTOPped; resume it
  /// so nothing stays frozen, then let the group finish on its own. This is the
  /// "minimal supervisor persistence" the spec requires.
  Future<void> recoverOrphans() async {
    final file = _stateFile;
    if (!file.existsSync()) return;
    try {
      final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final pgid = data['pgid'] as int?;
      if (pgid != null && _launcher.groupAlive(pgid)) {
        _launcher.cont(pgid); // never leave a frozen group behind
        _errorCtrl.add('Recovered a paused app (pgid $pgid) from a previous '
            'launcher session; resumed it.');
      }
    } catch (_) {
      // Corrupt state file — ignore.
    } finally {
      await _clearPersisted();
      await _returnToLauncher();
    }
  }

  // --- Helpers -------------------------------------------------------------

  Future<void> _returnToLauncher() async {
    await _sway
        .runCommand('workspace number ${_settings.launcherWorkspace}');
    await _sway.runCommand('[app_id=${_settings.launcherAppId}] focus');
  }

  void _emit(AppInstance inst, LifecycleState to) {
    inst.state = assertTransition(inst.state, to);
    _stateCtrl.add(inst.state);
  }

  void _finalize(AppInstance inst) {
    if (identical(_active, inst)) _active = null;
  }

  static String? _classOf(Map<String, dynamic> node) {
    final wp = node['window_properties'];
    return wp is Map ? wp['class'] as String? : null;
  }

  /// Enumerates PIDs whose process group equals [pgid] by scanning /proc.
  /// Lets us correlate windows created by a wrapper/child of the launched exec.
  static Set<int> _groupPids(int pgid) {
    final pids = <int>{};
    final proc = Directory('/proc');
    if (!proc.existsSync()) return pids;
    for (final ent in proc.listSync()) {
      final base = ent.path.split('/').last;
      final pid = int.tryParse(base);
      if (pid == null) continue;
      try {
        final stat = File('/proc/$pid/stat').readAsStringSync();
        final close = stat.lastIndexOf(')');
        if (close < 0) continue;
        final fields = stat.substring(close + 2).split(' ');
        if (int.tryParse(fields[2]) == pgid) pids.add(pid);
      } on FileSystemException {
        // race: process vanished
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
    await f.writeAsString(jsonEncode({
      'id': inst.id,
      'pgid': inst.pgid,
      'pid': inst.pid,
      'con_id': inst.conId,
      'state': inst.state.name,
    }));
  }

  Future<void> _clearPersisted() async {
    final f = _stateFile;
    if (await f.exists()) await f.delete();
  }

  Future<void> dispose() async {
    await _stateCtrl.close();
    await _signalCtrl.close();
    await _errorCtrl.close();
  }
}
