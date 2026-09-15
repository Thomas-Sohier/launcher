// Layer 4 — runtime registry entry (§6.3).
//
//   { id, entry, pid, pgid, con_id, app_id, class, workspace, state }
//
// This is the "runtime truth" of a launched app. It is intentionally separate
// from config (MenuEntry) and is never persisted to config.toml.

import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

/// Représentation en mémoire du processus et de la surface Wayland d'un jeu actif.
class AppInstance {
  AppInstance({
    required this.entry,
    required this.process,
    required this.pid,
    required this.pgid,
    required this.workspace,
    this.startTimeTicks,
    LifecycleState state = LifecycleState.starting,
    DateTime? startedAt,
  })  : _state = state,
        startedAt = startedAt ?? DateTime.now();

  /// Identifiant stable issu de config.toml (§6.3 `id`).
  String get id => entry.id;

  /// Définition de configuration du jeu lancé.
  final CatalogApplication entry;

  /// Handle du processus système Dart (surveillance de terminaison/crash).
  final ProcessHandle process;

  /// PID du processus leader.
  final int pid;

  /// PGID (Process Group ID) ciblé par les signaux POSIX kill(-pgid).
  final int pgid;

  /// Start time used to reject a stale PID during crash recovery.
  final int? startTimeTicks;

  /// Workspace Sway hébergeant la fenêtre (généralement 2).
  final int workspace;

  /// Horodatage de lancement pour le calcul du temps de jeu.
  final DateTime startedAt;

  // --- Propriétés de surface Wayland / Sway (résolues après corrélation §6.4) ---
  int? _conId;
  String? _appId;
  String? _windowClass;

  int? get conId => _conId;
  String? get appId => _appId;
  String? get windowClass => _windowClass;

  bool get hasWindow => _conId != null;

  // --- Machine à états sécurisée (FSM) ---
  LifecycleState _state;
  LifecycleState get state => _state;

  /// Valide automatiquement la conformité de la transition.
  set state(LifecycleState nextState) {
    _state = assertTransition(_state, nextState);
  }

  void transitionTo(LifecycleState nextState) {
    _state = assertTransition(_state, nextState);
  }

  /// Associe atomiquement la fenêtre Sway dès que la corrélation PID est établie.
  void attachWindow({
    required int conId,
    String? appId,
    String? windowClass,
  }) {
    _conId = conId;
    _appId = appId;
    _windowClass = windowClass;
  }

  /// Invalide la référence de conteneur lorsque Sway émet un événement de fermeture.
  void detachWindow() {
    _conId = null;
  }

  // --- Helpers de comportement et de diagnostic ---

  bool get isPausable => entry.launchSpec.profile == AppProfile.pausable;
  bool get isRunning => _state == LifecycleState.running;
  bool get isPaused => _state == LifecycleState.paused;
  bool get isTransitioning => _state.isTransitioning;

  /// Durée de la session de jeu actuelle.
  Duration get sessionDuration => DateTime.now().difference(startedAt);

  /// Sérialisation pour le fichier d'état de crash recovery (`active.json`, §6.13).
  Map<String, dynamic> toJson() => {
        'id': id,
        'pgid': pgid,
        'pid': pid,
        'con_id': _conId,
        'workspace': workspace,
        'state': _state.name,
        'started_at': startedAt.toIso8601String(),
      };

  @override
  String toString() =>
      'AppInstance(id:$id pid:$pid pgid:$pgid con:$_conId ws:$workspace '
      'state:${_state.name} duration:${sessionDuration.inMinutes}m)';
}
