// Signaux POSIX vers une application, groupe ou arbre de processus (§6.1).

import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class ProcessControl {
  ProcessControl({required ProcFs proc, PosixSignals? signals})
    : _proc = proc,
      _injectedSignals = signals;

  final ProcFs _proc;
  final PosixSignals? _injectedSignals;

  /// Résolu à l'usage : la construction ne touche pas à la FFI POSIX, donc
  /// reste possible hors Linux (tests, repli).
  PosixSignals get _signals => _injectedSignals ?? PosixSignals.instance;

  bool pause(ProcessScope scope) => _send(scope, 'SIGSTOP', Signals.sigstop);

  bool resume(ProcessScope scope) => _send(scope, 'SIGCONT', Signals.sigcont);

  /// Steam's reaper outlives every process of its game (it is their
  /// subreaper), so a tree is alive exactly as long as its root.
  bool isAlive(ProcessScope scope) => scope.isTree
      ? _signals.pidAlive(scope.id)
      : _signals.groupAlive(scope.id);

  bool exists(int pid) => _signals.pidAlive(pid);

  Set<int> members(ProcessScope scope) =>
      scope.isTree ? _proc.treeMembers(scope.id) : _proc.groupMembers(scope.id);

  /// Whether [pid] is one of [scope], without a scan of every process.
  bool contains(ProcessScope scope, int pid) => scope.isTree
      ? _proc.isInTree(pid, scope.id)
      : _proc.stat(pid)?.pgid == scope.id;

  /// Arrêt gracieux avec secours forcé (§6.9) : SIGTERM et SIGCONT (au cas où
  /// l'application était en pause), attente jusqu'à [timeout], puis SIGKILL.
  Future<void> terminate(ProcessScope scope, Duration timeout) async {
    if (!isAlive(scope)) {
      Log.process.info('terminate $scope: already gone');
      return;
    }
    Log.process.info('terminate $scope (timeout ${timeout.inMilliseconds} ms)');
    final elapsed = Stopwatch()..start();

    _sendOrThrow(scope, 'SIGTERM', Signals.sigterm);
    // Un processus suspendu ne traite SIGTERM qu'une fois réveillé.
    _sendOrThrow(scope, 'SIGCONT', Signals.sigcont);
    if (await _waitForExit(scope, timeout)) {
      Log.process.info(
        '$scope exited after SIGTERM (${elapsed.elapsedMilliseconds} ms)',
      );
      return;
    }

    Log.process.warning(
      '$scope survived SIGTERM for ${timeout.inMilliseconds} ms: SIGKILL',
    );
    _sendOrThrow(scope, 'SIGKILL', Signals.sigkill);
    if (!await _waitForExit(scope, _killGrace)) {
      throw ProcessControlException(
        'Process group ${scope.id} survived termination timeout',
      );
    }
    Log.process.info(
      '$scope gone after SIGKILL (${elapsed.elapsedMilliseconds} ms)',
    );
  }

  static const _killGrace = Duration(milliseconds: 450);

  /// Attente adaptative (20 ms puis jusqu'à 100 ms) sur une horloge monotone.
  Future<bool> _waitForExit(ProcessScope scope, Duration timeout) async {
    final elapsed = Stopwatch()..start();
    var delayMs = 20;
    while (isAlive(scope)) {
      if (elapsed.elapsed >= timeout) return false;
      await Future<void>.delayed(Duration(milliseconds: delayMs));
      delayMs = (delayMs * 2).clamp(20, 100);
    }
    return true;
  }

  /// Un refus n'est une erreur que si l'application vit encore.
  void _sendOrThrow(ProcessScope scope, String name, int signal) {
    if (!_send(scope, name, signal) && isAlive(scope)) {
      throw ProcessControlException(
        'Could not send $name to process group ${scope.id}',
      );
    }
  }

  bool _send(ProcessScope scope, String name, int signal) {
    final sent = scope.isTree
        ? _signalTree(scope.id, signal)
        : _signals.sendToGroup(scope.id, signal);
    if (sent) {
      Log.process.info('$name sent to $scope');
    } else {
      Log.process.warning('$name NOT delivered to $scope');
    }
    return sent;
  }

  /// Sends [signal] to every process of the tree. A second pass catches a
  /// child forked during the first. True when the root got the signal.
  bool _signalTree(int root, int signal) {
    if (root <= 1) {
      throw ArgumentError.value(root, 'root', 'Refusing to signal pid <= 1.');
    }
    final signalled = <int>{};
    var rootSignalled = false;
    for (var pass = 0; pass < 2; pass++) {
      for (final pid in _proc.treeMembers(root).difference(signalled)) {
        signalled.add(pid);
        final sent = _signals.sendToPid(pid, signal);
        if (pid == root) rootSignalled = sent;
      }
    }
    return rootSignalled;
  }
}
