// Layer 4 — lifecycle finite-state machine (§6.2).
//
//   stopped → starting → running → pausing → paused → resuming → running
//   running/paused → stopping → stopped
//   (any launch/transition failure) → failed  [terminal]
//
// During a transition (starting/pausing/resuming/stopping) Guide events are
// ignored to avoid state races (§6.2, §6.12).

/// États possibles d'une application dans le cycle de vie du launcher.
enum LifecycleState {
  stopped,
  starting,
  running,
  pausing,
  paused,
  resuming,
  stopping,
  failed;

  /// Vrai pendant qu'une transition asynchrone est en cours.
  bool get isTransitioning =>
      this == LifecycleState.starting ||
      this == LifecycleState.pausing ||
      this == LifecycleState.resuming ||
      this == LifecycleState.stopping;

  /// Vrai pour les états où le processus système / process group est censé exister.
  bool get isActive =>
      this == LifecycleState.starting ||
      this == LifecycleState.running ||
      this == LifecycleState.pausing ||
      this == LifecycleState.paused ||
      this == LifecycleState.resuming ||
      this == LifecycleState.stopping;

  /// Vrai si l'application est dans un état final (terminée ou plantée au démarrage).
  bool get isTerminal => this == LifecycleState.stopped || this == LifecycleState.failed;

  bool get isRunning => this == LifecycleState.running;
  bool get isPaused => this == LifecycleState.paused;

  Set<LifecycleState> get allowedTransitions => kAllowedTransitions[this] ?? const <LifecycleState>{};

  /// Vérifie si une transition vers [to] est valide sans lever d'exception.
  bool canTransitionTo(LifecycleState to) {
    if (this == to) return true;
    return allowedTransitions.contains(to);
  }

  /// Valide la transition vers [to] et renvoie le nouvel état.
  LifecycleState assertTransitionTo(LifecycleState to) {
    if (this == to) return to;
    if (!allowedTransitions.contains(to)) {
      throw FsmError(this, to);
    }
    return to;
  }
}

/// Matrice des transitions légales de la FSM (§6.2).
const Map<LifecycleState, Set<LifecycleState>> kAllowedTransitions = {
  LifecycleState.stopped: {
    LifecycleState.starting,
  },
  LifecycleState.starting: {
    LifecycleState.running,
    LifecycleState.stopping,
    LifecycleState.failed,
  },
  LifecycleState.running: {
    LifecycleState.pausing,
    LifecycleState.stopping,
    LifecycleState.stopped,
    LifecycleState.failed,
  },
  LifecycleState.pausing: {
    LifecycleState.paused,
    LifecycleState.failed,
  },
  LifecycleState.paused: {
    LifecycleState.resuming,
    LifecycleState.stopping,
    LifecycleState.stopped,
    LifecycleState.failed,
  },
  LifecycleState.resuming: {
    LifecycleState.running,
    LifecycleState.failed,
  },
  LifecycleState.stopping: {
    LifecycleState.stopped,
    LifecycleState.failed,
  },
  LifecycleState.failed: {
    LifecycleState.stopped,
  },
};

/// Exception spécialisée signalant une violation des règles de la FSM.
class FsmError extends StateError {
  FsmError(this.from, this.to)
      : super(
          'Illegal lifecycle transition: ${from.name} → ${to.name} '
          '(allowed from ${from.name}: [${from.allowedTransitions.map((s) => s.name).join(', ')}])',
        );

  final LifecycleState from;
  final LifecycleState to;
}

/// Fonction utilitaire de validation (rétro-compatible avec le code existant).
LifecycleState assertTransition(LifecycleState from, LifecycleState to) {
  return from.assertTransitionTo(to);
}
