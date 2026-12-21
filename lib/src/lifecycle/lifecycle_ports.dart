import 'package:flutter/foundation.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

/// Fenêtre d'application vue par le compositeur, sans type propre à un
/// compositeur : [id] est opaque pour l'orchestrateur.
@immutable
class CompositorWindow {
  const CompositorWindow({
    required this.id,
    this.pid,
    this.appId,
    this.windowClass,
  });

  final int id;
  final int? pid;
  final String? appId;
  final String? windowClass;
}

enum CompositorWindowChange { opened, focused, closed }

@immutable
class CompositorWindowEvent {
  const CompositorWindowEvent(this.change, this.window);

  final CompositorWindowChange change;
  final CompositorWindow window;
}

/// Échec d'une intention de compositeur (traduit par l'implémentation).
class CompositorException implements Exception {
  const CompositorException(this.message);

  final String message;

  @override
  String toString() => 'CompositorException: $message';
}

/// Paramètres strictement nécessaires à l'orchestrateur de cycle de vie.
/// Les réglages visuels ne franchissent pas cette frontière.
/// State of the launcher interface around an active application.
enum GuideSessionState { closed, acquiring, open, retained, returning, error }

/// Native window boundary. It deliberately has no Flutter or GTK dependency.
abstract interface class GuideWindowPort {
  Future<void> show();
  Future<void> hide();
}

/// Read-only lifecycle view consumed by UI observers.
@immutable
class LifecycleSnapshot {
  const LifecycleSnapshot({
    required this.state,
    required this.applicationId,
    required this.title,
    this.pid,
    this.pgid,
    this.conId,
    this.guideState = GuideSessionState.closed,
    this.inputIsolationState = InputIsolationState.released,
    this.inputIsolationGeneration = 0,
  });

  final LifecycleState state;
  final String applicationId;
  final String title;
  final int? pid;
  final int? pgid;
  final int? conId;
  final GuideSessionState guideState;
  final InputIsolationState inputIsolationState;
  final int inputIsolationGeneration;

  @override
  bool operator ==(Object other) =>
      other is LifecycleSnapshot &&
      state == other.state &&
      applicationId == other.applicationId &&
      title == other.title &&
      pid == other.pid &&
      pgid == other.pgid &&
      conId == other.conId &&
      guideState == other.guideState &&
      inputIsolationState == other.inputIsolationState &&
      inputIsolationGeneration == other.inputIsolationGeneration;

  @override
  int get hashCode => Object.hash(
    state,
    applicationId,
    title,
    pid,
    pgid,
    conId,
    guideState,
    inputIsolationState,
    inputIsolationGeneration,
  );
}

class LifecycleOptions {
  const LifecycleOptions({
    required this.launchTimeout,
    required this.closeTimeout,
    this.isolationTimeout = const Duration(seconds: 2),
  });

  final Duration launchTimeout;
  final Duration closeTimeout;
  final Duration isolationTimeout;
}

/// Handle minimal d'un processus, testable sans créer de processus réel.
abstract interface class ProcessHandle {
  int get pid;
  Future<int> get exitCode;
}

class ProcessLaunch {
  const ProcessLaunch({
    required this.process,
    required this.pid,
    required this.pgid,
    this.startTimeTicks,
  });

  final ProcessHandle process;
  final int pid;
  final int pgid;

  /// Linux `/proc/<pid>/stat` start time. It prevents PID reuse during recovery.
  final int? startTimeTicks;
}

/// Port de contrôle des groupes de processus.
abstract interface class ProcessPort {
  Future<ProcessLaunch> launch(CatalogApplication application);
  bool stopGroup(int pgid);
  bool continueGroup(int pgid);
  bool groupAlive(int pgid);
  bool pidInGroup(int pid, int pgid);
  Set<int> groupPids(int pgid);
  Future<void> terminateGroup(int pgid, Duration timeout);
}

/// Implémenté par les adaptateurs capables de vérifier l'identité d'un PID
/// persistant. Les doubles de test peuvent omettre cette capacité.
abstract interface class ProcessIdentityPort {
  bool identityMatches(PausedSessionRecord record);
}

/// Contrat du compositeur : l'orchestrateur exprime des intentions, chaque
/// implémentation (Sway, gamescope…) les traduit. Les échecs lèvent
/// [CompositorException].
abstract interface class CompositorPort {
  /// Fenêtres apparues, focalisées ou fermées.
  Stream<CompositorWindowEvent> get onWindow;

  /// Première fenêtre appartenant à l'un des [pids], ou null.
  Future<CompositorWindow?> findWindow(Set<int> pids);

  /// Place une fenêtre d'application nouvellement apparue et l'affiche.
  Future<void> presentApplication(int windowId, {required bool fullscreen});

  /// Réaffiche l'application ([windowId] null si sa fenêtre est inconnue).
  Future<void> showApplication(int? windowId);

  /// Ramène le launcher au premier plan.
  Future<void> showLauncher();

  /// Rallume l'écran. Silencieux en cas d'échec.
  Future<void> wakeDisplay();

  Future<void> close();
}

@immutable
class PausedSessionRecord {
  const PausedSessionRecord({
    required this.pid,
    required this.pgid,
    this.startTimeTicks,
  });

  final int pid;
  final int pgid;
  final int? startTimeTicks;
}

/// Persistance minimale nécessaire à la récupération après crash.
abstract interface class PausedSessionStore {
  Future<PausedSessionRecord?> read();
  Future<void> write(PausedSessionRecord record);
  Future<void> clear();
}
