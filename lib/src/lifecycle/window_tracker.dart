// Corrélation entre les fenêtres du compositeur et les processus d'une
// application (§6.4), puis suivi de la fenêtre de la session active.

import 'dart:async';

import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class WindowTracker {
  WindowTracker({
    required CompositorPort compositor,
    required ProcessPort process,
    required void Function(String message) onError,
    required AppInstance? Function() activeSession,
    required void Function(AppInstance inst, Object error) onDisplayFailed,
    this.pollInterval = const Duration(seconds: 1),
  }) : _compositor = compositor,
       _process = process,
       _onError = onError,
       _activeSession = activeSession,
       _onDisplayFailed = onDisplayFailed {
    _windowSub = compositor.onWindow.listen(handleEvent);
  }

  final CompositorPort _compositor;
  final ProcessPort _process;
  final void Function(String message) _onError;
  final AppInstance? Function() _activeSession;
  final void Function(AppInstance inst, Object error) _onDisplayFailed;
  late final StreamSubscription<CompositorWindowEvent> _windowSub;

  /// Période du repli, pour une fenêtre annoncée avant que son processus soit
  /// connu. Longue : chaque tour parcourt `/proc` pendant l'écran de lancement.
  final Duration pollInterval;

  ({AppInstance owner, Completer<CompositorWindow> found})? _pending;
  Future<void>? _adopting;

  /// True when a process of [inst] opened [window].
  bool owns(AppInstance inst, CompositorWindow window) {
    final pid = window.pid;
    return pid != null && (pid == inst.pid || _pidsOf(inst).contains(pid));
  }

  /// Attend la première fenêtre de [inst] : réactif aux événements reçus par
  /// [handleEvent] et à la fin du processus, avec un repli par sondage. Null après [timeout], si
  /// l'application s'arrête ou si [isCancelled] devient vrai.
  Future<CompositorWindow?> waitFor(
    AppInstance inst, {
    required Duration timeout,
    required bool Function() isCancelled,
  }) async {
    final found = Completer<CompositorWindow>();
    final pending = (owner: inst, found: found);
    _pending = pending;
    final waiting = Stopwatch()..start();
    // Closed or crashed while starting: noticed at once. Once only, since
    // children may outlive the leader.
    var ended = false;
    final exit = inst.process.exitCode
        .then<CompositorWindow?>((_) => null, onError: (_) => null)
        .whenComplete(() => ended = true);
    try {
      final first = await _find(inst, report: false);
      if (first != null) return first;
      while (waiting.elapsed < timeout &&
          !isCancelled() &&
          _process.isAlive(inst.scope)) {
        final announced = await _nextAnnounced(found, ended ? null : exit);
        if (announced != null) return announced;
        final window = await _find(inst, report: true);
        if (window != null) return window;
      }
      return null;
    } finally {
      if (identical(_pending?.found, found)) _pending = null;
    }
  }

  /// Reçoit chaque événement de fenêtre du compositeur : termine l'attente de
  /// [waitFor], puis suit la fenêtre de la session active.
  void handleEvent(CompositorWindowEvent event) {
    _completeWait(event);
    final inst = _activeSession();
    if (inst == null) return;
    final current = inst.windowId;
    if (event.change == CompositorWindowChange.closed &&
        current != null &&
        event.window.id == current) {
      Log.lifecycle.info('window $current of "${inst.id}" closed');
      inst.detachWindow();
    }
    if (event.change == CompositorWindowChange.opened &&
        event.window.id != current &&
        !identical(_pending?.owner, inst) &&
        !inst.state.isTerminal &&
        inst.state != LifecycleState.stopping &&
        owns(inst, event.window)) {
      _scheduleAdopt(inst, event.window);
    }
  }

  Future<void> dispose() => _windowSub.cancel();

  void _completeWait(CompositorWindowEvent event) {
    final pending = _pending;
    if (pending == null || pending.found.isCompleted) return;
    if (event.change == CompositorWindowChange.closed) return;
    if (owns(pending.owner, event.window)) {
      pending.found.complete(event.window);
    }
  }

  /// Serializes adoptions so rapid `opened` events complete in arrival order
  /// and cannot race to leave an older window attached. Runs immediately when
  /// idle.
  void _scheduleAdopt(AppInstance inst, CompositorWindow window) {
    final previous = _adopting;
    final current = previous == null
        ? _adopt(inst, window)
        : previous.then((_) => _adopt(inst, window));
    late final Future<void> tracked;
    tracked = current.whenComplete(() {
      if (identical(_adopting, tracked)) _adopting = null;
    });
    _adopting = tracked;
    unawaited(tracked);
  }

  /// A process of the application opened another window after the first one
  /// (an AppImage frontend that starts the real game, for instance). The
  /// newest window becomes the application's: under gamescope, the first one
  /// alone would stay on screen while the game renders unseen.
  Future<void> _adopt(AppInstance inst, CompositorWindow window) async {
    if (!identical(_activeSession(), inst) ||
        inst.state.isTerminal ||
        inst.state == LifecycleState.stopping) {
      return;
    }
    if (inst.windowId == window.id) return;
    try {
      await _compositor.adoptApplicationWindow(window.id);
      if (!identical(_activeSession(), inst) ||
          inst.state.isTerminal ||
          inst.state == LifecycleState.stopping) {
        return;
      }
      inst.attachWindow(window);
      Log.lifecycle.info(
        'adopted window ${window.id} (pid ${window.pid}) of "${inst.id}"',
      );
    } catch (e) {
      if (inst.state == LifecycleState.starting &&
          e is CompositorException &&
          e.message.contains('no application presented')) {
        Log.lifecycle.fine(
          'ignoring transient adopt failure while starting "${inst.id}": $e',
        );
        return;
      }
      _onDisplayFailed(inst, e);
    }
  }

  /// La fenêtre annoncée par un événement, ou null après [pollInterval] ou à
  /// la fin du processus ([exit]).
  Future<CompositorWindow?> _nextAnnounced(
    Completer<CompositorWindow> found,
    Future<CompositorWindow?>? exit,
  ) async {
    final tick = Completer<CompositorWindow?>();
    final timer = Timer(pollInterval, tick.complete);
    try {
      return await Future.any([found.future, tick.future, ?exit]);
    } finally {
      timer.cancel();
    }
  }

  Future<CompositorWindow?> _find(
    AppInstance inst, {
    required bool report,
  }) async {
    try {
      return await _compositor.findWindow(_pidsOf(inst));
    } catch (e) {
      if (report) _onError('window lookup failed during startup: $e');
      return null;
    }
  }

  Set<int> _pidsOf(AppInstance inst) => {
    inst.pid,
    ..._process.windowPids(inst.scope),
  };
}
