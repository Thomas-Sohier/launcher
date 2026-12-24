// Layer 4 — runtime registry entry (§6.3): the "runtime truth" of a launched
// application. It is intentionally separate from config (MenuEntry) and is
// never persisted to config.toml.

import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';

/// Représentation en mémoire du processus et de la fenêtre d'une application.
class AppInstance {
  AppInstance({
    required this.entry,
    required ProcessLaunch launch,
    LifecycleState state = LifecycleState.starting,
  }) : _launch = launch,
       _state = state;

  /// Définition de l'application lancée.
  final CatalogApplication entry;
  final ProcessLaunch _launch;

  /// Identifiant stable issu de config.toml (§6.3 `id`).
  String get id => entry.id;

  /// Handle du processus leader (surveillance de terminaison/crash).
  ProcessHandle get process => _launch.process;
  int get pid => _launch.pid;

  /// Processus visés par la pause, la reprise et la fermeture.
  ProcessScope get scope => _launch.scope;

  /// Ce qui permet de la retrouver après un crash du launcher.
  ProcessIdentity get identity => _launch.identity;

  bool get isPausable => entry.launchSpec.profile == AppProfile.pausable;

  /// Fenêtre affichée, null avant la corrélation (§6.4) ou après sa fermeture.
  CompositorWindow? get window => _window;
  int? get windowId => _window?.id;
  CompositorWindow? _window;

  void attachWindow(CompositorWindow window) => _window = window;
  void detachWindow() => _window = null;

  /// The compositor shows it, running or frozen, and not the launcher.
  bool inFront = true;

  LifecycleState get state => _state;
  LifecycleState _state;

  /// Lève si la transition n'est pas permise par la machine à états.
  void transitionTo(LifecycleState next) {
    _state = assertTransition(_state, next);
  }

  @override
  String toString() =>
      'AppInstance(id:$id pid:$pid scope:$scope window:$windowId '
      'state:${_state.name})';
}
