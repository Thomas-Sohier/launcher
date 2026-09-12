// Layer 4 — lifecycle finite-state machine (§6.2).
//
//   stopped → starting → running → pausing → paused → resuming → running
//   running/paused → stopping → stopped
//   (any launch/transition failure) → failed  [terminal]
//
// During a transition (starting/pausing/resuming/stopping) Guide events are
// ignored to avoid state races (§6.2, §6.12).

enum LifecycleState {
  stopped,
  starting,
  running,
  pausing,
  paused,
  resuming,
  stopping,
  failed,
}

extension LifecycleStateX on LifecycleState {
  /// True while a transition is in flight — Guide is ignored here.
  bool get isTransitioning =>
      this == LifecycleState.starting ||
      this == LifecycleState.pausing ||
      this == LifecycleState.resuming ||
      this == LifecycleState.stopping;

  /// True for states where a process/group is expected to exist.
  bool get isActive =>
      this == LifecycleState.starting ||
      this == LifecycleState.running ||
      this == LifecycleState.pausing ||
      this == LifecycleState.paused ||
      this == LifecycleState.resuming ||
      this == LifecycleState.stopping;
}

/// Legal transitions of the FSM. Kept as data so it is trivially testable and
/// so [FsmError] can report the offending edge precisely.
const Map<LifecycleState, Set<LifecycleState>> kAllowedTransitions = {
  LifecycleState.stopped: {LifecycleState.starting},
  LifecycleState.starting: {
    LifecycleState.running,
    LifecycleState.failed,
    LifecycleState.stopping,
  },
  LifecycleState.running: {
    LifecycleState.pausing,
    LifecycleState.stopping,
    LifecycleState.stopped, // natural exit / crash detected
    LifecycleState.failed,
  },
  LifecycleState.pausing: {LifecycleState.paused, LifecycleState.failed},
  LifecycleState.paused: {
    LifecycleState.resuming,
    LifecycleState.stopping,
    LifecycleState.stopped,
    LifecycleState.failed,
  },
  LifecycleState.resuming: {LifecycleState.running, LifecycleState.failed},
  LifecycleState.stopping: {LifecycleState.stopped, LifecycleState.failed},
  LifecycleState.failed: {LifecycleState.stopped},
};

class FsmError extends StateError {
  FsmError(this.from, this.to)
      : super('Illegal lifecycle transition: $from → $to');
  final LifecycleState from;
  final LifecycleState to;
}

/// Validates and returns [to], throwing [FsmError] on an illegal edge.
LifecycleState assertTransition(LifecycleState from, LifecycleState to) {
  if (from == to) return to;
  final allowed = kAllowedTransitions[from] ?? const {};
  if (!allowed.contains(to)) throw FsmError(from, to);
  return to;
}
