import 'package:flutter/foundation.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

/// Événement de fenêtre transmis par un adaptateur de compositeur.
@immutable
class SwayWindowEvent {
  const SwayWindowEvent(this.change, Map<String, dynamic> container)
    : _container = container;

  final String change;
  final Map<String, dynamic> _container;
  Map<String, dynamic> get container => Map.unmodifiable(_container);

  int? get conId => container['id'] as int?;
  int? get pid => container['pid'] as int?;
  String? get appId => container['app_id'] as String?;
  String? get windowClass {
    final wp = container['window_properties'];
    return wp is Map ? wp['class'] as String? : null;
  }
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
    required this.launcherWorkspace,
    required this.appWorkspace,
    required this.launcherAppId,
    required this.launchTimeout,
    required this.closeTimeout,
    this.isolationTimeout = const Duration(seconds: 2),
  });

  final int launcherWorkspace;
  final int appWorkspace;
  final String launcherAppId;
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

/// Port de pilotage et d'observation de Sway.
abstract interface class SwayPort {
  Stream<SwayWindowEvent> get onWindow;
  Future<Map<String, dynamic>> getTree();
  Map<String, dynamic>? findWindowByPids(
    Map<String, dynamic> tree,
    Set<int> pids,
  );
  Future<bool> runCommand(String command);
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
