// Flux sortants du cycle de vie : états, signaux de navigation et erreurs.

import 'dart:async';

import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

enum ControllerSignal { home, guideMenu, pausedOverlay, launching, error }

class LifecycleEvents {
  final _states = StreamController<LifecycleState>.broadcast();
  final _signals = StreamController<ControllerSignal>.broadcast();
  final _errors = StreamController<LifecycleError>.broadcast();

  Stream<LifecycleState> get states => _states.stream;
  Stream<ControllerSignal> get signals => _signals.stream;
  Stream<LifecycleError> get errors => _errors.stream;

  /// Sans effet après [close], comme [signal] : une fermeture d'application
  /// commencée avant l'arrêt du launcher doit aller à son terme.
  void state(LifecycleState state) {
    if (!_states.isClosed) _states.add(state);
  }

  void signal(ControllerSignal signal) {
    if (!_signals.isClosed) _signals.add(signal);
  }

  /// Les erreurs destinées à l'UI sont aussi journalisées (une seule source).
  /// Après [close], seulement journalisées.
  void error(LifecycleErrorKind kind, Object detail, {required String title}) {
    Log.lifecycle.warning('${kind.name}: $detail');
    if (!_errors.isClosed) _errors.add(LifecycleError(kind, title: title));
  }

  Future<void> close() async {
    await _states.close();
    await _signals.close();
    await _errors.close();
  }
}
