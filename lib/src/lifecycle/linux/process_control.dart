// Pause, reprise et arrêt d'une application (§6.1) : par son cgroup quand elle
// en a un, sinon par signaux POSIX à son groupe ou à son arbre de processus.

import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:switch_launcher/src/lifecycle/linux/app_cgroups.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class ProcessControl {
  ProcessControl({
    required ProcFs proc,
    required AppCgroups cgroups,
    PosixSignals? signals,
  }) : _proc = proc,
       _cgroups = cgroups,
       _injectedSignals = signals;

  final ProcFs _proc;
  final AppCgroups _cgroups;
  final PosixSignals? _injectedSignals;

  /// Résolu à l'usage : la construction ne touche pas à la FFI POSIX, donc
  /// reste possible hors Linux (tests, repli).
  PosixSignals get _signals => _injectedSignals ?? PosixSignals.instance;

  /// The cgroup stops everything at once, unseen by the processes; those of
  /// the application that live elsewhere (a Flatpak started by a script) get
  /// the signal.
  bool pause(ProcessScope scope) {
    final group = _cgroups.of(scope.id);
    if (group == null || !_cgroups.freeze(group)) {
      return _send(scope, 'SIGSTOP', Signals.sigstop);
    }
    final outside = members(scope).difference(_cgroups.members(group));
    for (final pid in outside) {
      _signals.sendToPid(pid, Signals.sigstop);
    }
    Log.process.info(
      '$scope frozen by its cgroup'
      '${outside.isEmpty ? '' : ' (${outside.length} outside, SIGSTOP)'}',
    );
    return true;
  }

  /// SIGCONT too, whoever stopped it: the application may have been paused by
  /// signal before it had its cgroup.
  bool resume(ProcessScope scope) {
    final group = _cgroups.of(scope.id);
    final signalled = _send(scope, 'SIGCONT', Signals.sigcont);
    if (group == null) return signalled;
    final thawed = _cgroups.thaw(group);
    if (thawed) Log.process.info('$scope thawed by its cgroup');
    return thawed;
  }

  /// Steam's reaper outlives every process of its game (it is their
  /// subreaper), so a tree is alive exactly as long as its root.
  bool isAlive(ProcessScope scope) => scope.isTree
      ? _signals.pidAlive(scope.id)
      : _signals.groupAlive(scope.id);

  bool exists(int pid) => _signals.pidAlive(pid);

  Set<int> members(ProcessScope scope) => _proc.members(scope);

  /// [members], plus those that left the group or the tree but not the
  /// application's cgroup.
  Set<int> allMembers(ProcessScope scope) {
    final group = _cgroups.of(scope.id);
    return {...members(scope), if (group != null) ..._cgroups.members(group)};
  }

  /// Whether [pid] is one of [scope], without a scan of every process.
  bool contains(ProcessScope scope, int pid) => scope.isTree
      ? _proc.isInTree(pid, scope.id)
      : _proc.stat(pid)?.pgid == scope.id;

  /// Arrêt gracieux avec secours forcé (§6.9) : SIGTERM et SIGCONT (au cas où
  /// l'application était en pause), attente jusqu'à [timeout], puis SIGKILL.
  /// Ce qui reste dans le cgroup est fermé de même, sans être une erreur.
  Future<void> terminate(ProcessScope scope, Duration timeout) async {
    if (!isAlive(scope)) {
      Log.process.info('terminate $scope: already gone');
      return;
    }
    Log.process.info('terminate $scope (timeout ${timeout.inMilliseconds} ms)');
    final elapsed = Stopwatch()..start();

    final group = _cgroups.of(scope.id);
    final escaped = group == null
        ? const <int>{}
        : _cgroups.members(group).difference(members(scope));
    bool running() =>
        isAlive(scope) || (group != null && _cgroups.members(group).isNotEmpty);

    _sendOrThrow(scope, 'SIGTERM', Signals.sigterm);
    for (final pid in escaped) {
      _signals.sendToPid(pid, Signals.sigterm);
    }
    // Un processus suspendu ne traite SIGTERM qu'une fois réveillé.
    _sendOrThrow(scope, 'SIGCONT', Signals.sigcont);
    for (final pid in escaped) {
      _signals.sendToPid(pid, Signals.sigcont);
    }
    if (group != null) _cgroups.thaw(group);
    if (await _waitForExit(running, timeout)) {
      Log.process.info(
        '$scope exited after SIGTERM (${elapsed.elapsedMilliseconds} ms)',
      );
      return;
    }

    Log.process.warning(
      '$scope survived SIGTERM for ${timeout.inMilliseconds} ms: forcing stop',
    );
    var killedByCgroup = false;
    if (group != null) {
      killedByCgroup = _cgroups.kill(group);
      if (!killedByCgroup) {
        killedByCgroup = await _cgroups.stopUnit(group);
      }
    }
    if (!killedByCgroup) {
      _sendSigkill(scope, group);
    }
    if (!await _waitForExit(running, _killGrace) && isAlive(scope)) {
      if (killedByCgroup) {
        _sendSigkill(scope, group);
        if (await _waitForExit(running, _killGrace) || !isAlive(scope)) {
          Log.process.info(
            '$scope gone after SIGKILL fallback '
            '(${elapsed.elapsedMilliseconds} ms)',
          );
          return;
        }
      }
      throw ProcessControlException(
        'Process group ${scope.id} survived termination timeout',
      );
    }
    Log.process.info(
      '$scope gone after forced stop (${elapsed.elapsedMilliseconds} ms)',
    );
  }

  void _sendSigkill(ProcessScope scope, String? group) {
    if (isAlive(scope)) _sendOrThrow(scope, 'SIGKILL', Signals.sigkill);
    if (group != null) {
      for (final pid in _cgroups.members(group)) {
        _signals.sendToPid(pid, Signals.sigkill);
      }
    }
  }

  static const _killGrace = Duration(milliseconds: 450);

  /// Attente adaptative (20 ms puis jusqu'à 100 ms) sur une horloge monotone.
  Future<bool> _waitForExit(bool Function() running, Duration timeout) async {
    final elapsed = Stopwatch()..start();
    var delayMs = 20;
    while (running()) {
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
