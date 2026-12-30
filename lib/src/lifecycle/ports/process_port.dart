// Contrat de lancement et de contrôle des applications. Aucun signal, chemin
// ou binaire ici : l'implémentation Linux est dans `lifecycle/linux/`.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';

/// The set of processes that make up one application: what pausing, resuming
/// and closing act on.
@immutable
class ProcessScope {
  /// The process group [id].
  const ProcessScope.group(this.id) : isTree = false;

  /// The process tree rooted at [id]. For an application that shares its
  /// group with something else (a Steam game inside the Steam client's
  /// group): only the tree is reached, never the client.
  const ProcessScope.tree(this.id) : isTree = true;

  final int id;
  final bool isTree;

  @override
  bool operator ==(Object other) =>
      other is ProcessScope && id == other.id && isTree == other.isTree;

  @override
  int get hashCode => Object.hash(id, isTree);

  @override
  String toString() => '${isTree ? 'process tree' : 'process group'} $id';
}

/// Handle minimal d'un processus, testable sans créer de processus réel.
abstract interface class ProcessHandle {
  int get pid;
  Future<int> get exitCode;
}

/// Why the store that starts a game did not take the wrapper or the variables
/// asked for ([ApplicationLaunchSpec.wrapper]). The game runs without them.
enum StoreOptionsIssue {
  /// The store is open and would undo the change.
  storeRunning,

  /// The player's own options leave no safe place for ours.
  tooComplex,

  /// Its settings were not found or could not be written.
  unavailable,

  /// Written, but not used when the game started.
  ignored,
}

class ProcessLaunch {
  const ProcessLaunch({
    required this.process,
    required this.scope,
    this.startTimeTicks,
    this.storeIssue,
  });

  final ProcessHandle process;
  final ProcessScope scope;

  /// Null when nothing was asked for, or when all of it was applied.
  final StoreOptionsIssue? storeIssue;

  /// See [ProcessIdentity.startTimeTicks].
  final int? startTimeTicks;

  int get pid => process.pid;

  ProcessIdentity get identity =>
      ProcessIdentity(pid: pid, scope: scope, startTimeTicks: startTimeTicks);
}

/// What identifies an application beyond the life of the launcher: enough to
/// find it again after a crash without mistaking another process for it.
@immutable
class ProcessIdentity {
  const ProcessIdentity({
    required this.pid,
    required this.scope,
    this.startTimeTicks,
  });

  final int pid;
  final ProcessScope scope;

  /// Start time of the process, in a unit of the implementation: it tells the
  /// application from a newer process that reuses its pid.
  final int? startTimeTicks;
}

/// Lance les applications et contrôle leurs processus.
abstract interface class ProcessPort {
  /// Starts [application]. For a Steam game it returns once the game itself
  /// runs, and throws [ProcessLaunchException] if it never does. While it
  /// waits, [isCancelled] is polled; once true the wait stops with
  /// [ProcessLaunchCancelledException].
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  });

  /// Freezes [scope]. False when it could not be reached.
  bool pause(ProcessScope scope);

  /// Unfreezes [scope]. False when it could not be reached.
  bool resume(ProcessScope scope);

  bool isAlive(ProcessScope scope);

  /// Completes once every process of [scope] is gone. Never completes after
  /// [dispose]: the application may well still run.
  Future<void> exited(ProcessScope scope);

  /// The pids a window of [scope] may announce: those of its processes, plus
  /// each one's pid inside its own pid namespace — a Flatpak app sees itself
  /// as pid 2 in its sandbox and says so.
  Set<int> windowPids(ProcessScope scope);

  /// Asks [scope] to exit, then forces it after [timeout]. Throws
  /// [ProcessControlException] if it survives.
  Future<void> terminate(ProcessScope scope, Duration timeout);

  /// True when the live process still is the one [identity] describes, not a
  /// newer one that reuses its pid.
  bool matches(ProcessIdentity identity);

  /// Stops and cleans up any leftover `switch_launcher-game-*.scope` cgroups
  /// from a previous launcher instance. Returns how many were cleaned up.
  Future<int> cleanupOrphanScopes();

  /// Stops following processes, without touching them.
  Future<void> dispose();
}

enum ProcessLaunchFailure {
  /// The Steam client runs where its games cannot be shown.
  steamElsewhere,

  /// Steam never started the game.
  steamNotStarted,
}

/// The application could not be started, for a reason the player can be told.
class ProcessLaunchException implements Exception {
  const ProcessLaunchException(this.reason);

  final ProcessLaunchFailure reason;

  @override
  String toString() => 'ProcessLaunchException: ${reason.name}';
}

/// The launch was abandoned through `isCancelled` before the app appeared.
class ProcessLaunchCancelledException implements Exception {
  const ProcessLaunchCancelledException();

  @override
  String toString() => 'ProcessLaunchCancelledException';
}

/// A running application could not be controlled (translated by the
/// implementation).
class ProcessControlException implements Exception {
  const ProcessControlException(this.message);

  final String message;

  @override
  String toString() => message;
}
