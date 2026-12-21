// Corrélation entre les fenêtres du compositeur et les processus d'une
// application (§6.4).

import 'dart:async';

import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';

class WindowTracker {
  WindowTracker({
    required CompositorPort compositor,
    required ProcessPort process,
    required void Function(String message) onError,
    this.pollInterval = const Duration(milliseconds: 150),
  }) : _compositor = compositor,
       _process = process,
       _onError = onError;

  final CompositorPort _compositor;
  final ProcessPort _process;
  final void Function(String message) _onError;

  /// Période du repli quand aucun événement n'annonce la fenêtre.
  final Duration pollInterval;

  ({AppInstance owner, Completer<CompositorWindow> found})? _pending;

  /// True when a process of [inst] opened [window].
  bool owns(AppInstance inst, CompositorWindow window) {
    final pid = window.pid;
    return pid != null && (pid == inst.pid || _pidsOf(inst).contains(pid));
  }

  /// Attend la première fenêtre de [inst] : réactif aux événements reçus par
  /// [handleEvent], avec un repli par sondage. Null après [timeout], si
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
    try {
      final first = await _find(inst, report: false);
      if (first != null) return first;
      while (waiting.elapsed < timeout &&
          !isCancelled() &&
          _process.isAlive(inst.scope)) {
        final announced = await _nextAnnounced(found);
        if (announced != null) return announced;
        final window = await _find(inst, report: true);
        if (window != null) return window;
      }
      return null;
    } finally {
      if (identical(_pending?.found, found)) _pending = null;
    }
  }

  /// À appeler pour chaque événement de fenêtre du compositeur.
  void handleEvent(CompositorWindowEvent event) {
    final pending = _pending;
    if (pending == null || pending.found.isCompleted) return;
    if (event.change == CompositorWindowChange.closed) return;
    if (owns(pending.owner, event.window)) {
      pending.found.complete(event.window);
    }
  }

  /// La fenêtre annoncée par un événement, ou null après [pollInterval].
  Future<CompositorWindow?> _nextAnnounced(
    Completer<CompositorWindow> found,
  ) async {
    final tick = Completer<CompositorWindow?>();
    final timer = Timer(pollInterval, tick.complete);
    try {
      return await Future.any([found.future, tick.future]);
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
