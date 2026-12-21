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
    this.launching = false,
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

  /// The launch veil is up: from the A press (a Steam game may take minutes
  /// to start, with no process to follow yet) until the player comes back to
  /// the launcher (Guide, quick menu, exit, failure). Once the game draws it
  /// hides the launcher, so the veil only shows while the game is not on
  /// screen yet.
  final bool launching;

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
      inputIsolationGeneration == other.inputIsolationGeneration &&
      launching == other.launching;

  @override
  int get hashCode => Object.hash(
    launching,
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
    this.steamWindowTimeout = const Duration(minutes: 3),
  });

  final Duration launchTimeout;

  /// Wait for a Steam game's window once the game has started: a Proton
  /// game can compile shaders for minutes before its first window.
  final Duration steamWindowTimeout;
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
    this.tree = false,
  });

  final ProcessHandle process;
  final int pid;
  final int pgid;

  /// True when the application is not a process group of its own but the
  /// process tree rooted at [pgid] (a Steam game inside the Steam client's
  /// group): signals then reach that tree only, never the client.
  final bool tree;

  /// Linux `/proc/<pid>/stat` start time. It prevents PID reuse during recovery.
  final int? startTimeTicks;
}

/// Port de contrôle des groupes de processus. With `tree: true`, [pgid]
/// names the root of a process tree instead (see [ProcessLaunch.tree]).
abstract interface class ProcessPort {
  /// Starts [application]. For a Steam game it returns once the game itself
  /// runs, and throws [ProcessLaunchException] if it never does. While it
  /// waits, [isCancelled] is polled; once true the wait stops with
  /// [ProcessLaunchCancelledException].
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  });
  bool stopGroup(int pgid, {bool tree = false});
  bool continueGroup(int pgid, {bool tree = false});
  bool groupAlive(int pgid, {bool tree = false});
  bool pidInGroup(int pid, int pgid, {bool tree = false});
  Set<int> groupPids(int pgid, {bool tree = false});

  /// The pids a window of the group may announce (`_NET_WM_PID`): those of
  /// [groupPids], plus each one's pid inside its own pid namespace — a
  /// Flatpak app sees itself as pid 2 in its sandbox and says so.
  Set<int> windowPids(int pgid, {bool tree = false});
  Future<void> terminateGroup(int pgid, Duration timeout, {bool tree = false});
}

/// The application could not be started (translated by the implementation).
class ProcessLaunchException implements Exception {
  const ProcessLaunchException(this.message);

  final String message;

  @override
  String toString() => 'ProcessLaunchException: $message';
}

/// The launch was abandoned through `isCancelled` before the app appeared.
class ProcessLaunchCancelledException implements Exception {
  const ProcessLaunchCancelledException();

  @override
  String toString() => 'ProcessLaunchCancelledException';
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

  /// Rattache à l'application en cours une autre de ses fenêtres, ouverte
  /// après coup par un process de son groupe (frontend qui lance le vrai
  /// jeu, splash puis fenêtre de jeu). Elle devient la fenêtre affichée quand
  /// l'application est au premier plan ; ne change pas ce qui est à l'écran
  /// sinon.
  Future<void> adoptApplicationWindow(int windowId);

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
    this.tree = false,
  });

  final int pid;
  final int pgid;
  final int? startTimeTicks;
  final bool tree;
}

/// Persistance minimale nécessaire à la récupération après crash.
abstract interface class PausedSessionStore {
  Future<PausedSessionRecord?> read();
  Future<void> write(PausedSessionRecord record);
  Future<void> clear();
}
