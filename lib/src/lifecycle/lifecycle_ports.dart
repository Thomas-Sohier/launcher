import 'package:switch_launcher/src/catalog/catalog_application.dart';

/// Événement de fenêtre transmis par un adaptateur de compositeur.
class SwayWindowEvent {
  const SwayWindowEvent(this.change, this.container);

  final String change;
  final Map<String, dynamic> container;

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
class LifecycleOptions {
  const LifecycleOptions({
    required this.launcherWorkspace,
    required this.appWorkspace,
    required this.launcherAppId,
    required this.launchTimeout,
    required this.closeTimeout,
  });

  final int launcherWorkspace;
  final int appWorkspace;
  final String launcherAppId;
  final Duration launchTimeout;
  final Duration closeTimeout;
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
  });

  final ProcessHandle process;
  final int pid;
  final int pgid;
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

/// Port de pilotage et d'observation de Sway.
abstract interface class SwayPort {
  Stream<SwayWindowEvent> get onWindow;
  Future<Map<String, dynamic>> getTree();
  Map<String, dynamic>? findWindowByPids(
      Map<String, dynamic> tree, Set<int> pids);
  Future<bool> runCommand(String command);
  Future<void> close();
}

class PausedSessionRecord {
  const PausedSessionRecord({required this.pid, required this.pgid});

  final int pid;
  final int pgid;
}

/// Persistance minimale nécessaire à la récupération après crash.
abstract interface class PausedSessionStore {
  Future<PausedSessionRecord?> read();
  Future<void> write(PausedSessionRecord record);
  Future<void> clear();
}
