// États internes d'InputPlumberInputService (non exportés).

import 'dart:async';

import 'package:launcher_input/launcher_input.dart';

/// Vie du service, à usage unique.
sealed class ServiceLife {
  const ServiceLife();
}

final class ServiceNotStarted extends ServiceLife {
  const ServiceNotStarted();
}

final class ServiceRunning extends ServiceLife {
  const ServiceRunning();
}

final class ServiceDisposed extends ServiceLife {
  const ServiceDisposed(this.done);

  /// Fin de la libération, partagée par les appels à `dispose`.
  final Future<void> done;
}

/// Lien avec le service InputPlumber. Chaque coupure ou essai pose une
/// nouvelle instance : un essai antérieur se reconnaît à son identité.
sealed class ServiceLink {
  /// Vrai tant que le retour reposera lui-même les réglages : les échecs ne
  /// remontent alors pas à l'appelant.
  bool get recovering => switch (this) {
        LinkAwaitingSignal() || LinkRestoring() => true,
        LinkConnected() || LinkAbandoned() => false,
      };
}

final class LinkConnected extends ServiceLink {}

/// Service ou manette disparu : rien à tenter avant son signal de retour.
final class LinkAwaitingSignal extends ServiceLink {}

/// Essai [attempt] de remise en place, programmé ou en cours.
final class LinkRestoring extends ServiceLink {
  LinkRestoring(this.attempt, this.timer);

  final int attempt;
  final Timer timer;
}

/// Essais épuisés : le prochain signal les relance.
final class LinkAbandoned extends ServiceLink {}

/// Ce que le service a reçu depuis son dernier (re)démarrage. Remplacé à chaque
/// coupure : une écriture antérieure ne marque alors qu'un objet abandonné.
final class ServiceSettings {
  /// Mode d'interception posé, null s'il est inconnu.
  int? mode;

  /// Périphériques virtuels envoyés, null si inconnus (jamais écrits, ou
  /// écriture en échec : InputPlumber l'a peut-être appliquée ou non).
  List<String>? targets;

  /// Le profil du launcher (palettes et gyro courants) est chargé.
  bool profileLoaded = false;

  /// L'activation du mode `pass` est posée. Charger un profil l'annule.
  bool activationSet = false;
}

/// YAML du profil d'origine, lu une fois et conservé à travers les coupures.
sealed class BaseProfile {
  const BaseProfile();
}

final class BaseProfileUnread extends BaseProfile {
  const BaseProfileUnread();
}

final class BaseProfileRead extends BaseProfile {
  const BaseProfileRead(this.yaml);

  /// Null si le service n'a aucun profil lisible.
  final String? yaml;
}

/// Isolation demandée par le launcher.
sealed class Isolation {
  const Isolation();

  /// Tout intercepter, même pendant une application.
  bool get interceptsAll => switch (this) {
        IsolationAcquiring() || IsolationAcquired() => true,
        IsolationReleased() ||
        IsolationReleasing() ||
        IsolationFailed() =>
          false,
      };

  /// État annoncé par le contrat.
  InputIsolationState get published => switch (this) {
        IsolationReleased() => InputIsolationState.released,
        IsolationAcquiring() => InputIsolationState.acquiring,
        IsolationAcquired() => InputIsolationState.acquired,
        IsolationReleasing(:final previous) => previous.published,
        IsolationFailed() => InputIsolationState.failed,
      };
}

final class IsolationReleased extends Isolation {
  const IsolationReleased();
}

// Les demandes en cours ne sont pas const : leur identité dit si une demande
// plus récente les a remplacées.

final class IsolationAcquiring extends Isolation {
  IsolationAcquiring();
}

final class IsolationAcquired extends Isolation {
  const IsolationAcquired();
}

final class IsolationReleasing extends Isolation {
  IsolationReleasing(this.previous);

  /// Ce que la libération remplace : annoncé tant qu'elle n'a pas abouti, et
  /// repris si elle échoue. Si c'est une demande encore en cours, son issue
  /// vient ici la remplacer.
  Isolation previous;
}

final class IsolationFailed extends Isolation {
  const IsolationFailed();
}
