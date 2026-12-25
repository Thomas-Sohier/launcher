// Récupération après crash (§6.13) : une application gelée par un launcher
// disparu est réveillée au démarrage suivant.

import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/ports/paused_session_store.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class PausedSessionRecovery {
  const PausedSessionRecovery({
    required PausedSessionStore store,
    required ProcessPort process,
    required void Function(LifecycleErrorKind kind, String detail) onReport,
  }) : _store = store,
       _process = process,
       _report = onReport;

  final PausedSessionStore _store;
  final ProcessPort _process;
  final void Function(LifecycleErrorKind kind, String detail) _report;

  /// True quand une application gelée a été trouvée (réveillée ou non) : le
  /// launcher doit alors reprendre l'écran.
  Future<bool> run() async {
    final ProcessIdentity? session;
    try {
      session = await _store.read();
    } catch (e) {
      _report(
        LifecycleErrorKind.pausedSessionLost,
        'Invalid paused session record: $e',
      );
      return false;
    }
    if (session == null) return false;
    final scope = session.scope;
    Log.lifecycle.info('paused session found: pid=${session.pid} $scope');

    final bool alive;
    try {
      alive = _process.isAlive(scope);
    } catch (error) {
      _report(
        LifecycleErrorKind.pausedSessionLost,
        'Could not inspect paused session group: $error',
      );
      return false;
    }
    if (!alive) {
      Log.lifecycle.info('recovery: $scope is gone, clearing the record');
      await _clear('Could not clear stale paused session');
      return false;
    }
    if (!_process.matches(session)) {
      await _clear('Could not clear stale paused session');
      _report(
        LifecycleErrorKind.pausedSessionLost,
        'Paused session identity no longer matches; no signal was sent.',
      );
      return false;
    }

    Log.lifecycle.info('recovery: resuming frozen $scope');
    if (_resume(scope)) {
      await _clear('Recovered process but could not clear its record');
      _report(
        LifecycleErrorKind.pausedSessionResumed,
        'Recovered and resumed frozen process group (${scope.id}).',
      );
    }
    return true;
  }

  bool _resume(ProcessScope scope) {
    final failure = 'Could not resume recovered process group (${scope.id})';
    try {
      if (_process.resume(scope)) return true;
      _report(LifecycleErrorKind.pausedSessionLost, '$failure.');
    } catch (error) {
      _report(LifecycleErrorKind.pausedSessionLost, '$failure: $error');
    }
    return false;
  }

  Future<void> _clear(String failure) async {
    try {
      await _store.clear();
    } catch (e) {
      // Nothing the player can act on: the record is checked again next time.
      Log.lifecycle.warning('$failure: $e');
    }
  }
}
