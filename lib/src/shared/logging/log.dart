// Journal centralisé : un logger nommé par domaine. Les appelants écrivent
// `Log.lifecycle.info('…')` ; le niveau et les destinations sont posés une
// seule fois par [LauncherLogging.install] (appelé dans `main`). Sans install
// (tests), rien n'est écrit.
//
// Règle : journaliser les décisions et les changements d'état, jamais une
// boucle chaude (frame, poll de 150 ms). Pas de secret ni de contenu de config
// complet dans un message.

import 'package:logging/logging.dart';

abstract final class Log {
  /// Démarrage, bootstrap, erreurs Flutter non rattrapées.
  static final app = Logger('app');

  /// Relevé agrégé des images hors budget, par écran.
  static final frames = Logger('frames');

  /// Machine d'état du cycle de vie (lancement, pause, reprise, teardown).
  static final lifecycle = Logger('lifecycle');

  /// Processus lancés, groupes suivis, signaux.
  static final process = Logger('process');

  /// Compositeur gamescope (sessions X11, appid, baselayer, focus).
  static final gamescope = Logger('gamescope');

  /// Compositeur Sway (IPC, fenêtres).
  static final sway = Logger('sway');

  /// Manettes, bindings, isolation d'entrée.
  static final input = Logger('input');

  /// Bouton Guide et overlay pause.
  static final guide = Logger('guide');

  /// Menu rapide en jeu.
  static final quickMenu = Logger('quickmenu');

  /// Profils de performance (TDP, profil, luminosité…).
  static final perf = Logger('perf');

  /// Catalogue d'applications, bibliothèque de jeux, historique.
  static final catalog = Logger('catalog');

  /// Fichier de configuration.
  static final config = Logger('config');

  /// Écran Paramètres.
  static final settings = Logger('settings');

  /// Effets sonores.
  static final audio = Logger('audio');

  /// Alimentation (veille, extinction…).
  static final power = Logger('power');

  /// Réseau.
  static final network = Logger('network');

  /// Batteries (machine et manettes).
  static final battery = Logger('battery');

  /// Bluetooth (découverte et appairage des manettes).
  static final bluetooth = Logger('bluetooth');
}
