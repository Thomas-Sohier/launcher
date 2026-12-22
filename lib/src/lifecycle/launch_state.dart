// Le lancement en cours : réservation, attente du processus, annulation et
// voile. [AppController] décide quand appeler chaque transition.

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';

class LaunchState {
  bool _reserved = false;
  CatalogApplication? _pending;
  bool _cancelled = false;
  bool _veil = false;

  /// Vrai de [begin] à [release] : aucun autre lancement n'est accepté.
  bool get reserved => _reserved;

  /// Lancement demandé, processus pas encore suivi (client Steam qui démarre).
  CatalogApplication? get pending => _pending;

  /// Lu par le port processus, qui abandonne à son prochain sondage.
  bool get cancelled => _cancelled;

  /// Voir [LifecycleSnapshot.launching].
  bool get veil => _veil;

  void begin(CatalogApplication entry) {
    _reserved = true;
    _pending = entry;
    _cancelled = false;
    _veil = true;
  }

  void cancel() => _cancelled = true;

  /// Le processus est suivi : le voile reste levé.
  void followed() => _pending = null;

  /// Aucun processus ne sera suivi.
  void abandon() {
    _pending = null;
    _veil = false;
  }

  void dropVeil() => _veil = false;

  void release() => _reserved = false;
}
