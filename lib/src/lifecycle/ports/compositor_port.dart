// Contrat du compositeur : ce que l'orchestrateur sait d'une fenêtre et ce
// qu'il peut demander. Ni Sway, ni gamescope, ni X11 ici.

import 'package:flutter/foundation.dart';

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

  /// Rallume l'écran, s'il ne le fait pas de lui-même.
  Future<void> wakeDisplay();

  Future<void> close();
}

/// Avertissements non bloquants rencontrés lors de la connexion au compositeur
/// (traduits en interface via `AppStrings` plutôt que d'exposer des logs bruts).
enum CompositorWarning { secondaryXwaylandUnavailable }

/// Résultat d'une connexion au compositeur accompagné de ses éventuels
/// avertissements non bloquants.
@immutable
final class CompositorConnection {
  const CompositorConnection(this.compositor, {this.warnings = const []});

  final CompositorPort compositor;
  final List<CompositorWarning> warnings;
}

/// Établit la liaison avec un compositeur. Une implémentation par compositeur ;
/// le choix se fait dans `providers/compositor_providers.dart`.
abstract interface class CompositorConnector {
  /// Rend un compositeur prêt à l'emploi, que l'appelant doit fermer. En cas
  /// d'échec, tout ce qui a été ouvert est refermé avant de lever
  /// [CompositorException].
  Future<CompositorPort> connect();
}

/// Connecteur capable de remonter des avertissements non bloquants lors de la
/// connexion (ex. second Xwayland indisponible sous gamescope).
abstract interface class DiagnosticCompositorConnector
    implements CompositorConnector {
  Future<CompositorConnection> connectWithWarnings();
}
