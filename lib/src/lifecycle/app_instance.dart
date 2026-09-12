// Layer 4 — runtime registry entry (§6.3).
//
//   { id, entry, pid, pgid, con_id, app_id, class, workspace, state }
//
// This is the "runtime truth" of a launched app. It is intentionally separate
// from config (MenuEntry) and is never persisted to config.toml.

import 'dart:io';

import '../config/config_model.dart';
import 'lifecycle_state.dart';

class AppInstance {
  AppInstance({
    required this.entry,
    required this.process,
    required this.pid,
    required this.pgid,
    required this.workspace,
    this.state = LifecycleState.starting,
  });

  /// Stable config id (§6.3 `id`).
  String get id => entry.id;
  final MenuEntry entry;

  /// The Dart process handle for exit-watching (natural termination/crash).
  final Process process;

  final int pid;
  final int pgid;

  /// Workspace the app was placed on (usually 2).
  final int workspace;

  /// Sway container id, resolved once the window is correlated (§6.4). May be
  /// null while `starting`.
  int? conId;
  String? appId;
  String? windowClass;

  LifecycleState state;

  bool get isPausable => entry.profile == AppProfile.pausable;

  @override
  String toString() =>
      'AppInstance(id:$id pid:$pid pgid:$pgid con:$conId ws:$workspace '
      'state:${state.name})';
}
