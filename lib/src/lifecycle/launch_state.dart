// Le lancement en cours : réservation, attente du processus, annulation et
// voile. [AppController] décide quand appeler chaque transition.

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';

/// Explicit phase of a launch so impossible flag combinations cannot exist.
sealed class LaunchPhase {
  const LaunchPhase();
}

/// No launch reserved, nothing waiting, no veil.
final class LaunchIdle extends LaunchPhase {
  const LaunchIdle();
}

/// Waiting for the process to be followed; always reserved and veiled.
final class LaunchWaitingProcess extends LaunchPhase {
  const LaunchWaitingProcess(this.entry, {this.cancelled = false});

  final CatalogApplication entry;
  final bool cancelled;
}

/// Process is followed; the launch veil is still up.
/// [reserved] stays true until `launch()` unwinds in `finally`.
final class LaunchVeiled extends LaunchPhase {
  const LaunchVeiled({required this.reserved});

  final bool reserved;
}

/// Neither waiting nor veiled, but `launch()` has not yet unwound.
final class LaunchReleasing extends LaunchPhase {
  const LaunchReleasing();
}

class LaunchState {
  LaunchPhase _phase = const LaunchIdle();

  LaunchPhase get phase => _phase;

  /// Vrai de [begin] à [release] : aucun autre lancement n'est accepté.
  bool get reserved => switch (_phase) {
    LaunchIdle() => false,
    LaunchWaitingProcess() || LaunchReleasing() => true,
    LaunchVeiled(:final reserved) => reserved,
  };

  /// Lancement demandé, processus pas encore suivi (client Steam qui démarre).
  CatalogApplication? get pending => switch (_phase) {
    LaunchWaitingProcess(:final entry) => entry,
    LaunchIdle() || LaunchVeiled() || LaunchReleasing() => null,
  };

  /// Lu par le port processus, qui abandonne à son prochain sondage.
  bool get cancelled => switch (_phase) {
    LaunchWaitingProcess(:final cancelled) => cancelled,
    LaunchIdle() || LaunchVeiled() || LaunchReleasing() => false,
  };

  /// Voir [LifecycleSnapshot.launching].
  bool get veil => switch (_phase) {
    LaunchWaitingProcess() || LaunchVeiled() => true,
    LaunchIdle() || LaunchReleasing() => false,
  };

  void begin(CatalogApplication entry) {
    _phase = LaunchWaitingProcess(entry);
  }

  void cancel() {
    if (_phase case LaunchWaitingProcess(:final entry, cancelled: false)) {
      _phase = LaunchWaitingProcess(entry, cancelled: true);
    }
  }

  /// Le processus est suivi : le voile reste levé.
  void followed() {
    if (_phase is LaunchWaitingProcess) {
      _phase = const LaunchVeiled(reserved: true);
    }
  }

  /// Aucun processus ne sera suivi.
  void abandon() {
    _phase = switch (_phase) {
      LaunchWaitingProcess() ||
      LaunchVeiled(reserved: true) ||
      LaunchReleasing() => const LaunchReleasing(),
      LaunchVeiled(reserved: false) || LaunchIdle() => const LaunchIdle(),
    };
  }

  void dropVeil() {
    _phase = switch (_phase) {
      LaunchVeiled(reserved: true) => const LaunchReleasing(),
      LaunchVeiled(reserved: false) => const LaunchIdle(),
      final other => other,
    };
  }

  void release() {
    _phase = switch (_phase) {
      LaunchVeiled() => const LaunchVeiled(reserved: false),
      LaunchWaitingProcess() ||
      LaunchReleasing() ||
      LaunchIdle() => const LaunchIdle(),
    };
  }
}
