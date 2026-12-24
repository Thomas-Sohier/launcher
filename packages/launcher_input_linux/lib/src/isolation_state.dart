// Où en est la captation exclusive (EVIOCGRAB) du worker d'entrée.
//
// Sans FFI : les transitions se testent sans matériel. Quels périphériques sont
// captés, seuls les périphériques le savent (`EvdevDevice.isGrabbed`).

import 'package:launcher_input/launcher_input.dart';

/// `request` est toujours la requête d'acquisition propriétaire des captations,
/// celle qu'une annulation tardive doit nommer pour les relâcher.
sealed class IsolationState {
  const IsolationState();

  /// Ce que voit le service.
  InputIsolationState get published => switch (this) {
        IsolationFree(:final afterFailure) => afterFailure
            ? InputIsolationState.failed
            : InputIsolationState.released,
        IsolationAcquiring() => InputIsolationState.acquiring,
        IsolationAcquired() => InputIsolationState.acquired,
        IsolationReleasing() => InputIsolationState.releasing,
        IsolationStillGrabbed() => InputIsolationState.failed,
      };

  /// Un passage de main attend le neutre sur ses propres minuteries, et aucune
  /// action locale ne doit devancer son acquittement.
  bool get inTransition => switch (this) {
        IsolationAcquiring() || IsolationReleasing() => true,
        IsolationFree() ||
        IsolationAcquired() ||
        IsolationStillGrabbed() =>
          false,
      };

  /// Null : isolation déjà prise ou en cours de passage de main.
  IsolationAcquiring? acquire(int request) => switch (this) {
        IsolationFree() => IsolationAcquiring(request),
        final IsolationStillGrabbed held =>
          IsolationAcquiring(request, previous: held),
        IsolationAcquiring() ||
        IsolationAcquired() ||
        IsolationReleasing() =>
          null,
      };

  /// Annulation d'une requête d'acquisition abandonnée par le service.
  ///
  /// Une acquisition en cours est seulement marquée. Si elle a déjà abouti (le
  /// délai a croisé la réponse), l'état redevient libre et l'appelant doit tout
  /// relâcher, sans quoi la captation resterait sans propriétaire.
  IsolationState cancel(int request) => switch (this) {
        IsolationAcquiring(request: final active, :final previous)
            when active == request =>
          IsolationAcquiring(request, previous: previous, cancelled: true),
        IsolationAcquired(request: final owner) ||
        IsolationStillGrabbed(request: final owner) when owner == request =>
          const IsolationFree(),
        IsolationFree() ||
        IsolationAcquiring() ||
        IsolationAcquired() ||
        IsolationReleasing() ||
        IsolationStillGrabbed() =>
          this,
      };

  ReleaseStep release({
    required bool staleGeneration,
    required bool anyGrabbed,
  }) {
    const nothingHeld =
        ReleaseAnswered(InputIsolationResultCode.released, null);
    const stale = ReleaseAnswered(InputIsolationResultCode.staleGeneration,
        'Isolation generation is no longer current.');
    const busy = ReleaseAnswered(
        InputIsolationResultCode.busy, 'Isolation transition is active.');
    return switch (this) {
      IsolationFree() => nothingHeld,
      IsolationAcquiring() ||
      IsolationReleasing() ||
      IsolationStillGrabbed() when !anyGrabbed =>
        nothingHeld,
      IsolationAcquiring() ||
      IsolationAcquired() ||
      IsolationReleasing() ||
      IsolationStillGrabbed() when staleGeneration =>
        stale,
      IsolationAcquiring() || IsolationReleasing() => busy,
      IsolationAcquired(:final request) ||
      IsolationStillGrabbed(:final request) =>
        ReleaseStarted(IsolationReleasing(request)),
    };
  }
}

/// Rien n'est capté ; [afterFailure] : la dernière demande a échoué.
final class IsolationFree extends IsolationState {
  const IsolationFree({this.afterFailure = false});

  final bool afterFailure;
}

/// Attend le neutre avant de capter.
final class IsolationAcquiring extends IsolationState {
  const IsolationAcquiring(this.request,
      {this.previous, this.cancelled = false});

  final int request;

  /// Captations déjà tenues au départ, à conserver si la tentative échoue.
  final IsolationStillGrabbed? previous;

  final bool cancelled;

  IsolationAcquired succeed() => IsolationAcquired(request);

  IsolationState fail() => previous ?? const IsolationFree(afterFailure: true);
}

final class IsolationAcquired extends IsolationState {
  const IsolationAcquired(this.request);

  final int request;

  /// Un périphérique branché depuis n'a pas pu être isolé.
  IsolationStillGrabbed degrade() => IsolationStillGrabbed(request);
}

/// Attend le neutre avant de relâcher.
final class IsolationReleasing extends IsolationState {
  const IsolationReleasing(this.request);

  final int request;

  IsolationFree succeed() => const IsolationFree();

  IsolationStillGrabbed fail() => IsolationStillGrabbed(request);
}

/// L'isolation a échoué mais des captations tiennent toujours : libération
/// expirée ou en erreur, ou nouveau périphérique resté hors isolation.
final class IsolationStillGrabbed extends IsolationState {
  const IsolationStillGrabbed(this.request);

  final int request;
}

sealed class ReleaseStep {
  const ReleaseStep();
}

/// La libération commence : attendre le neutre.
final class ReleaseStarted extends ReleaseStep {
  const ReleaseStarted(this.state);

  final IsolationReleasing state;
}

/// Réponse immédiate, sans changer d'état.
final class ReleaseAnswered extends ReleaseStep {
  const ReleaseAnswered(this.code, this.message);

  final InputIsolationResultCode code;
  final String? message;
}

/// Capte les périphériques qui ne le sont pas encore (le noyau refuse un second
/// EVIOCGRAB). En cas d'échec, relâche ceux captés ici, jamais les autres, puis
/// relance l'erreur.
void grabMissing<T>(
  Iterable<T> devices, {
  required bool Function(T) isGrabbed,
  required void Function(T) grab,
  required void Function(T) ungrab,
}) {
  final grabbedHere = <T>[];
  try {
    for (final device in devices) {
      if (isGrabbed(device)) continue;
      grab(device);
      grabbedHere.add(device);
    }
  } catch (_) {
    for (final device in grabbedHere) {
      try {
        ungrab(device);
      } catch (_) {
        // Au mieux : l'erreur d'origine compte plus que celle-ci.
      }
    }
    rethrow;
  }
}
