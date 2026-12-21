// Fin d'une application dont le launcher n'est pas le parent, ou pas
// entièrement : enfants laissés par un processus lancé, jeu Steam.

import 'dart:async';

import 'package:launcher_linux_ffi/process_exit.dart';
import 'package:switch_launcher/src/lifecycle/linux/process_control.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';

/// Completes with true once the process exited, with false when the system
/// cannot tell.
typedef ExitWait = Future<bool> Function(int pid);

class ExitWatcher {
  /// [wait] remplace l'attente du noyau dans les tests.
  ExitWatcher({
    required ProcessControl control,
    required this.pollInterval,
    ExitWait? wait,
  }) : _control = control,
       _wait = wait;

  final ProcessControl _control;
  final ExitWait? _wait;
  final ProcessExits _exits = ProcessExits();

  /// Rythme du repli, quand le noyau ne peut pas annoncer la fin.
  final Duration pollInterval;
  bool _disposed = false;

  /// Voir [ProcessPort.exited]. Un arbre vit autant que sa racine ; d'un
  /// groupe, on attend un membre, puis un autre, jusqu'au dernier.
  Future<void> exited(ProcessScope scope) async {
    while (_control.isAlive(scope)) {
      final pid = scope.isTree ? scope.id : _control.members(scope).firstOrNull;
      final gone = pid != null && await (_wait ?? _exits.of)(pid);
      if (_disposed) return Completer<void>().future;
      // Un processus terminé que son parent n'a pas encore recueilli compte
      // toujours comme vivant.
      if (!gone || _control.exists(pid)) {
        await Future<void>.delayed(pollInterval);
        if (_disposed) return Completer<void>().future;
      }
    }
  }

  Future<void> dispose() {
    _disposed = true;
    return _exits.dispose();
  }
}
