import 'dart:io';
import 'dart:ui' show Size;

/// Immutable, side-effect-free translations for the kiosk UI.
///
/// Keeping the selected language in this value makes localisation reactive when
/// it is exposed through Riverpod, instead of relying on mutable global state.
class AppStrings {
  const AppStrings(this.language);

  final String language;

  bool get isFrench =>
      language == 'fr' ||
      (language == 'auto' &&
          Platform.localeName.toLowerCase().startsWith('fr'));

  String text(String english) => isFrench ? (_fr[english] ?? english) : english;

  /// `Label: value`, with the French space before the colon.
  /// The custom performance mode, short enough for a segment.
  String get customModeShort => isFrench ? 'Perso' : 'Custom';

  String labelled(String label, Object value) =>
      '${text(label)}${isFrench ? ' :' : ':'} $value';

  /// Lifecycle messages are neutral English (`Head: detail`, built by
  /// `AppController`); the heads are translated here, the detail (system
  /// text, titles) is kept as is.
  String lifecycleError(String message) {
    if (!isFrench) return message;
    if (message.startsWith('Bad state: ')) {
      return lifecycleError(message.substring('Bad state: '.length));
    }
    final spawn = RegExp(r'^Failed to spawn "(.*)": (.*)$').firstMatch(message);
    if (spawn != null) {
      return labelled('Démarrage de « ${spawn[1]} » impossible', spawn[2]!);
    }
    final launch = RegExp(
      r'^Launch of "(.*)" failed: (.*)$',
    ).firstMatch(message);
    if (launch != null) {
      return labelled(
        'Lancement de « ${launch[1]} » échoué',
        lifecycleError(launch[2]!),
      );
    }
    final whole = _lifecycleHead(message);
    if (whole != null) return whole;
    final cut = message.indexOf(': ');
    if (cut > 0) {
      final head = _lifecycleHead(message.substring(0, cut));
      if (head != null) {
        return labelled(head, lifecycleError(message.substring(cut + 2)));
      }
    }
    return text(message);
  }

  static const _lifecycleSuffixes = {
    ' after exit': ' après la sortie',
    ' after lifecycle failure': ' après l’échec',
    ' after recovery': ' après la récupération',
  };

  /// Translates a lifecycle head (sentence or `Head`), tolerating a lowercase
  /// first letter, a known ` after …` suffix, a `(pgid)` and a final period.
  String? _lifecycleHead(String head) {
    final direct = _fr[head];
    if (direct != null) return direct;
    var s = head;
    var tail = '';
    final period = s.endsWith('.');
    if (period) s = s.substring(0, s.length - 1);
    final id = RegExp(r'^(.*) \((\d+)\)$').firstMatch(s);
    if (id != null) {
      s = id[1]!;
      tail = ' (${id[2]})';
    }
    for (final e in _lifecycleSuffixes.entries) {
      if (s.endsWith(e.key)) {
        s = s.substring(0, s.length - e.key.length);
        tail = e.value + tail;
        break;
      }
    }
    final observe = RegExp(r'^Could not observe process (\d+)$').firstMatch(s);
    if (observe != null) {
      return 'Impossible de suivre le processus ${observe[1]}$tail';
    }
    final adopt = RegExp(
      r'^[Cc]ould not adopt window of "(.+)"$',
    ).firstMatch(s);
    if (adopt != null) {
      return 'Impossible de rattacher la fenêtre de « ${adopt[1]} »$tail';
    }
    final pause = RegExp(
      r'^[Cc]ould not pause application for (.+)$',
    ).firstMatch(s);
    if (pause != null) {
      return 'Impossible de mettre l’application en pause (${pause[1]})$tail';
    }
    if (s.isEmpty) return null;
    final base = _fr['${s[0].toUpperCase()}${s.substring(1)}'];
    if (base == null) return null;
    return '$base$tail${period ? '.' : ''}';
  }

  /// `‹ filter · count ›` in the "All software" grid.
  String filterLabel(String filter, int count) =>
      '‹ ${text(filter)} · $count ›';

  /// The Guide row: a verb, where the Power menu's "Sleep" is a noun.
  String get sleepAction => isFrench ? 'Mettre en veille' : 'Sleep';

  /// The input backend cannot learn a binding (InputService.canLearn).
  String get cannotLearnGuide =>
      text('This controller cannot reassign the Guide button.');

  String applicationCount(int count) => isFrench
      ? '$count application${count > 1 ? 's' : ''}'
      : '$count application${count == 1 ? '' : 's'}';

  String gameCount(int count) => isFrench
      ? '$count jeu${count > 1 ? 'x' : ''}'
      : '$count game${count == 1 ? '' : 's'}';

  String folderCount(int count) => switch (count) {
    0 => isFrench ? 'Aucun dossier' : 'No folders',
    _ when isFrench => '$count dossier${count > 1 ? 's' : ''}',
    _ => '$count folder${count == 1 ? '' : 's'}',
  };

  String connectedControllers(int count) => isFrench
      ? '$count manette${count == 1 ? '' : 's'} connectée${count == 1 ? '' : 's'}'
      : '$count controller${count == 1 ? '' : 's'} connected';

  /// Body of the prompt shown before a retained session is closed to start
  /// another application.
  String closeToStart(String running, String target) => isFrench
      ? '« $running » va être fermé pour démarrer « $target ». '
            'La progression non sauvegardée sera perdue.'
      : '"$running" will be closed to start "$target". '
            'Unsaved progress will be lost.';

  /// Status bar date: "jeu. 22 oct." / "Thu 22 Oct".
  String shortDate(DateTime date) => isFrench
      ? '${_frDays[date.weekday - 1]} ${date.day} ${_frMonths[date.month - 1]}'
      : '${_enDays[date.weekday - 1]} ${date.day} ${_enMonths[date.month - 1]}';

  /// Battery time left or to full: "2 h 10", "45 min".
  String batteryTime(Duration d) => d.inHours > 0
      ? '${d.inHours} h ${(d.inMinutes % 60).toString().padLeft(2, '0')}'
      : '${d.inMinutes} min';

  String batteryTimeSpoken(String time, {required bool charging}) => charging
      ? (isFrench ? 'pleine dans $time' : '$time until full')
      : (isFrench ? '$time restantes' : '$time remaining');

  String lowBattery(int percent, {required bool critical}) => isFrench
      ? 'Batterie ${critical ? 'critique' : 'faible'} : $percent %'
      : 'Battery ${critical ? 'critical' : 'low'}: $percent %';

  String lowControllerBattery(String name, int? percent) {
    final level = percent == null ? '' : ' ($percent %)';
    return isFrench
        ? 'Batterie de manette faible : $name$level'
        : 'Controller battery low: $name$level';
  }

  /// How long ago [at] was: "à l’instant", "il y a 12 min", "il y a 2 h",
  /// "il y a 3 j", then the plain date for anything older than a week.
  String ago(DateTime at, DateTime now) {
    final elapsed = now.difference(at);
    if (elapsed.inMinutes < 1) return isFrench ? 'à l’instant' : 'just now';
    if (elapsed.inHours < 1) {
      return isFrench
          ? 'il y a ${elapsed.inMinutes} min'
          : '${elapsed.inMinutes} min ago';
    }
    if (elapsed.inDays < 1) {
      return isFrench
          ? 'il y a ${elapsed.inHours} h'
          : '${elapsed.inHours} h ago';
    }
    if (elapsed.inDays < 7) {
      return isFrench
          ? 'il y a ${elapsed.inDays} j'
          : '${elapsed.inDays} d ago';
    }
    return shortDate(at);
  }

  /// Time played: "25 min jouées", "1 h 30 jouées", whole hours from 10 h.
  /// Null under a minute.
  String? played(Duration time) {
    if (time.inMinutes < 1) return null;
    final minutes = time.inMinutes % 60;
    final span = time.inHours < 1
        ? '${time.inMinutes} min'
        : time.inHours >= 10 || minutes == 0
        ? '${time.inHours} h'
        : '${time.inHours} h ${'$minutes'.padLeft(2, '0')}';
    return isFrench ? '$span jouées' : '$span played';
  }

  /// Uptime: "3 j 4 h", "5 h 12 min", "12 min".
  String uptime(Duration up) {
    if (up.inMinutes < 1) {
      return isFrench ? 'moins d’une minute' : 'under a minute';
    }
    if (up.inHours < 1) return '${up.inMinutes} min';
    if (up.inDays < 1) {
      return '${up.inHours} h ${up.inMinutes % 60} min';
    }
    return isFrench
        ? '${up.inDays} j ${up.inHours % 24} h'
        : '${up.inDays} d ${up.inHours % 24} h';
  }

  /// Free space of the disk the launcher runs from: "312 Go libres sur 503".
  String diskFree(int free, int total) => isFrench
      ? '${_gigabytes(free)} Go libres sur ${_gigabytes(total, noDecimals: true)}'
      : '${_gigabytes(free)} GB free of ${_gigabytes(total, noDecimals: true)}';

  /// Display size in physical pixels: "1920 × 1080".
  String resolution(Size size) =>
      '${size.width.round()} × ${size.height.round()}';

  String _gigabytes(int bytes, {bool noDecimals = false}) {
    const gigabyte = 1000 * 1000 * 1000;
    final value = bytes / gigabyte;
    if (noDecimals) return '${value.round()}';
    final onePlace = value.toStringAsFixed(1);
    return isFrench ? onePlace.replaceAll('.', ',') : onePlace;
  }

  static const _frDays = [
    'lun.',
    'mar.',
    'mer.',
    'jeu.',
    'ven.',
    'sam.',
    'dim.',
  ];
  static const _enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _frMonths = [
    'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
    'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
  ];
  static const _enMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String get controllerHelp => isFrench
      ? 'Les périphériques d’entrée compatibles sont détectés automatiquement.'
      : 'Compatible input devices are detected automatically.';
}

const _fr = <String, String>{
  'Configuration reloaded': 'Configuration rechargée',
  'Configuration not reloaded': 'Configuration non rechargée',
  'Show hidden folders': 'Afficher les dossiers cachés',
  'Hide hidden folders': 'Masquer les dossiers cachés',
  'This controller cannot reassign the Guide button.':
      'Le bouton Guide ne peut pas être réassigné sur cette manette.',
  'Steam is open on the desktop: close it to launch this game.':
      'Steam est ouvert sur le Bureau : fermez-le pour lancer ce jeu.',
  'Steam did not start the game.': "Steam n'a pas démarré le jeu.",
  'Quick settings': 'Réglages rapides',
  'Bluetooth': 'Bluetooth',
  'Airplane mode': 'Mode avion',
  'Turned on': 'Activé',
  'Turned off': 'Désactivé',
  'Toggle': 'Basculer',
  'Wi-Fi could not be switched': 'Impossible de changer le Wi-Fi',
  'Bluetooth could not be switched': 'Impossible de changer le Bluetooth',
  'Airplane mode could not be switched': 'Impossible de changer le mode avion',
  'Radio control is not available on this platform':
      'Le contrôle des radios n’est pas disponible sur cette plateforme',
  'Performance HUD': 'Affichage des performances',
  'HUD hidden': 'Masquées',
  'FPS': 'FPS',
  'Frame rate': 'Images/s',
  'Compact': 'Compact',
  'Detailed': 'Détaillé',
  'FPS limit': 'Limite d’images par seconde',
  'No limit': 'Illimitée',
  'GPU clock': 'Fréquence GPU',
  'Upscaling': 'Mise à l’échelle',
  'Sharpness': 'Netteté',
  'Linear': 'Linéaire',
  'Nearest': 'Plus proche voisin',
  'Pixel': 'Pixel',
  'Display tuning is not available on this platform':
      'Les réglages d’affichage ne sont pas disponibles sur cette plateforme',
  'Performance overlay is not available on this platform':
      'L’affichage des performances n’est pas disponible sur cette plateforme',
  'Brightness': 'Luminosité',
  'Performance profile': 'Profil de performance',
  'Power limit (TDP)': 'Limite de puissance (TDP)',
  'Low power': 'Économie d’énergie',
  'Balanced': 'Équilibré',
  'Performance': 'Performance',
  'Could not change the setting': 'Réglage impossible',
  'The power limit control did not appear':
      'Le réglage de puissance (TDP) n’est pas apparu',
  'Quick settings are not available on this platform':
      'Les réglages rapides ne sont pas disponibles sur cette plateforme',
  'Brightness control is not available':
      'Réglage de la luminosité indisponible',
  'No backlight found': 'Aucun rétroéclairage trouvé',
  'Screen off': 'Extinction de l’écran',
  'Never': 'Jamais',
  'Idle time on the home screen; the machine stays awake':
      'Inactivité à l’accueil ; la machine ne se met pas en veille',
  'steamos-manager is not available': 'steamos-manager est indisponible',
  'System Settings': 'Paramètres système',
  'Language': 'Langue',
  'Automatic': 'Automatique',
  'French': 'Français',
  'English': 'Anglais',
  'Library': 'Bibliothèque',
  'Audio': 'Audio',
  'Sources': 'Sources',
  'Local folders': 'Dossiers locaux',
  'Grid': 'Grille',
  'Not applied yet': 'Pas encore appliqué',
  'Sources shown as a folder tile on the home screen':
      'Sources affichées en tuile dossier sur l’accueil',
  'Last launched first, or the order of the configuration':
      'Dernier lancé en premier, ou ordre de la configuration',
  'Controllers': 'Manettes',
  'Guide button': 'Bouton Guide',
  'Connected controllers': 'Manettes connectées',
  'Connected': 'Connectée',
  'No controllers detected': 'Aucune manette détectée',
  'Connect a controller and refresh the list.':
      'Connectez une manette puis actualisez la liste.',
  'Test inputs': 'Tester les entrées',
  'Press the Guide button now.': 'Appuyez maintenant sur le bouton Guide.',
  'Reassign Guide button': 'Réassigner le bouton Guide',
  'Input test': 'Test des entrées',
  'Left stick': 'Stick gauche',
  'Right stick': 'Stick droit',
  'Guide button detected': 'Bouton Guide détecté',
  'Guide button not detected': 'Bouton Guide non détecté',
  'No activity yet': 'Aucune activité',
  'Last activity': 'Dernière activité',
  'Disconnected': 'Déconnectée',
  'Unavailable': 'Indisponible',
  'Appearance': 'Apparence',
  'Accent colour': 'Couleur d’accentuation',
  'Tile shape': 'Forme des tuiles',
  'Home screen': 'Écran d’accueil',
  'Status bar': 'Barre d’état',
  'Clock': 'Horloge',
  '24-hour': '24 heures',
  '12-hour': '12 heures',
  'Hidden': 'Masquée',
  'Network': 'Réseau',
  'Controller battery': 'Batterie des manettes',
  'Wired network': 'Réseau filaire',
  'Wi-Fi': 'Wi-Fi',
  'Offline': 'Hors ligne',
  'Charging': 'En charge',
  'Time': 'Heure',
  'Home': 'Accueil',
  'Folder organisation': 'Organisation en dossiers',
  'Tile order': 'Ordre des tuiles',
  'Tiles per row': 'Tuiles par rangée',
  'Interface size': 'Taille de l’interface',
  'Adjust': 'Ajuster',
  'Launching': 'Lancement',
  'Starting…': 'Démarrage…',
  'B to cancel': 'B pour annuler',
  'Refresh': 'Actualiser',
  'About': 'À propos',
  'Version': 'Version',
  'Machine': 'Machine',
  'Operating system': 'Système',
  'Kernel': 'Noyau',
  'Uptime': 'Démarré depuis',
  'Disk': 'Disque',
  'Display': 'Affichage',
  'IP address': 'Adresse IP',
  'Unknown': 'Inconnu',
  'Loading…': 'Chargement…',
  'On': 'Oui',
  'Off': 'Non',
  'None': 'Aucun',
  'All sources': 'Toutes les sources',
  'Steam': 'Steam',
  'Flatpak': 'Flatpak',
  'An application is already active; ignoring launch.':
      'Une application est déjà active : lancement ignoré.',
  'Could not show quick menu': 'Impossible d’afficher le menu rapide',
  'Could not hide quick menu': 'Impossible de masquer le menu rapide',
  'Could not return to application': 'Impossible de revenir à l’application',
  'Could not return to launcher': 'Impossible de revenir au lanceur',
  'Could not clear paused session': 'Impossible d’effacer la session en pause',
  'Could not hide Guide menu': 'Impossible de masquer le menu Guide',
  'Could not hide Guide menu before close':
      'Impossible de masquer le menu Guide avant la fermeture',
  'Could not release input': 'Impossible de libérer les entrées',
  'InputPlumber: the controller could not be restored':
      'InputPlumber : manette non reprise après son redémarrage',
  'Could not terminate application': 'Impossible de terminer l’application',
  'Could not terminate failed launch':
      'Impossible de terminer le lancement échoué',
  'Window lookup failed during startup':
      'Recherche de la fenêtre échouée au démarrage',
  'Could not retain session at launcher':
      'Impossible de conserver la session au lanceur',
  'Application closed, but input isolation could not be released.':
      'Application fermée, mais l’isolation des entrées n’a pas pu être levée.',
  'Could not show the launcher at startup':
      'Impossible d’afficher le lanceur au démarrage',
  'Invalid paused session record':
      'Enregistrement de session en pause invalide',
  'Could not inspect paused session group':
      'Impossible d’inspecter le groupe de la session en pause',
  'Could not clear stale paused session':
      'Impossible d’effacer la session en pause périmée',
  'Paused session identity no longer matches; no signal was sent.':
      'L’identité de la session en pause ne correspond plus ; aucun signal envoyé.',
  'Could not resume recovered process group':
      'Impossible de reprendre le groupe de processus récupéré',
  'Recovered process but could not clear its record':
      'Processus récupéré, mais son enregistrement n’a pas pu être effacé',
  'Recovered and resumed frozen process group':
      'Groupe de processus gelé récupéré et repris',
  'Could not restore input after stale Guide operation':
      'Impossible de rétablir les entrées après une opération Guide périmée',
  'Could not restore application after Guide error':
      'Impossible de rétablir l’application après une erreur du Guide',
  'Could not restore input after Guide error':
      'Impossible de rétablir les entrées après une erreur du Guide',
  'Guide operation failed while disposing':
      'Opération du Guide échouée pendant l’arrêt',
  'Could not show Guide menu': 'Impossible d’afficher le menu Guide',
  'Application could not be restored safely':
      'L’application n’a pas pu être rétablie en sécurité',
  'Could not resume process group':
      'Impossible de reprendre le groupe de processus',
  'Could not resume process group for close':
      'Impossible de reprendre le groupe de processus avant la fermeture',
  'Could not close application': 'Impossible de fermer l’application',
  'Could not stop process group': 'Impossible d’arrêter le groupe de processus',
  'Application exited while pausing':
      'L’application s’est arrêtée pendant la mise en pause',
  'Application exited while resuming':
      'L’application s’est arrêtée pendant la reprise',
  'Application exited while returning to session':
      'L’application s’est arrêtée pendant le retour à la session',
  'Could not return to launcher after pause':
      'Impossible de revenir au lanceur après la mise en pause',
  'Paused session could not be persisted':
      'La session en pause n’a pas pu être enregistrée',
  'Lifecycle setup failed': 'Préparation du cycle de vie échouée',
  'No window appeared within timeout':
      'Aucune fenêtre n’est apparue dans le délai imparti',
  'Applications': 'Applications',
  'Installed applications': 'Applications installées',
  'Steam games': 'Jeux Steam',
  'Close Steam after the game': 'Fermer Steam après la partie',
  'FSR 4 in Windows games': 'FSR 4 dans les jeux Windows',
  'Flatpak applications': 'Applications Flatpak',
  'Desktop entries': 'Entrées de bureau',
  'Refresh applications': 'Actualiser les applications',
  'Refresh now': 'Actualiser',
  'Applications refreshed': 'Applications actualisées',
  'Square': 'Carré',
  'Custom': 'Personnalisé',
  'Blue': 'Bleu',
  'Purple': 'Violet',
  'White': 'Blanc',
  'Grid columns': 'Colonnes de la grille',
  'Tiles per row in a folder and in All software':
      'Tuiles par rangée dans un dossier et dans Tous les logiciels',
  'Green': 'Vert',
  'Red': 'Rouge',
  'Paused': 'En pause',
  'Paused for': 'En pause depuis',
  'Confirm': 'Confirmer',
  'Yes, shut down': 'Oui, éteindre',
  'Yes, restart': 'Oui, redémarrer',
  'The machine will shut down. The launcher follows.':
      'La machine va s’éteindre. Le launcher s’arrête avec elle.',
  'The machine will restart. The launcher follows.':
      'La machine va redémarrer. Le launcher repart avec elle.',
  'Resume': 'Reprendre',
  'Return to launcher': 'Retour au launcher',
  'Game kept paused': 'Jeu gardé en pause',
  'Switch game': 'Changer de jeu',
  'Eco': 'Éco',
  'Perf': 'Perf',
  'Smooth': 'Lisse',
  'Sharp pixels': 'Pixels nets',
  'FSR': 'FSR',
  'NIS': 'NIS',
  'Pixel art': 'Pixel art',
  'Unlimited FPS': 'FPS illimités',
  'The game profile will open when ready':
      'Le profil du jeu s’ouvrira au démarrage',
  'Mode': 'Mode',
  'Stats': 'Stats',
  'Advanced': 'Avancé',
  'Power (TDP)': 'Puissance (TDP)',
  'Default profile': 'Profil par défaut',
  'Modified': 'Modifié',
  'Auto': 'Auto',
  'Adjusting switches to the custom mode': 'Le réglage passe en mode Perso',
  'Performance settings are not available on this machine':
      'Les réglages de performance ne sont pas disponibles sur cette machine',
  'The current mode cannot be read': 'Mode actuel illisible pour le moment',
  'The current display level cannot be read':
      'Niveau d’affichage illisible pour le moment',
  'Reset': 'Réinitialiser',
  'Collapse': 'Replier',
  'Airplane': 'Avion',
  'Touchpad': 'Pavé tactile',
  'Gyroscope': 'Gyroscope',
  'The touchpad could not be switched': 'Impossible de changer le pavé tactile',
  'The gyroscope could not be switched': 'Impossible de changer le gyroscope',
  'Controller sensors cannot be switched on this machine':
      'Les capteurs de la manette ne sont pas réglables sur cette machine',
  'Game profile': 'Profil du jeu',
  'Close game': 'Fermer le jeu',
  'Close game?': 'Fermer le jeu ?',
  'Unsaved progress will be lost.':
      'La progression non enregistrée sera perdue.',
  'session of': 'session de',
  'Settings': 'Paramètres',
  'No apps configured': 'Aucune application configurée',
  'Change': 'Modifier',
  'Select': 'Sélectionner',
  'Back': 'Retour',
  'Close': 'Fermer',
  'Start': 'Démarrer',
  'Open': 'Ouvrir',
  'Run': 'Lancer',
  'Power': 'Alimentation',
  'Power options': 'Options d’alimentation',
  'Sleep': 'Veille',
  'Restart': 'Redémarrer',
  'Power off': 'Éteindre',
  'Options': 'Options',
  'Favorites': 'Favoris',
  'All software': 'Tous les logiciels',
  'Last launched': 'Dernier lancement',
  'All': 'Tout',
  'Emulation': 'Émulation',
  'PC games': 'Jeux PC',
  'My additions': 'Mes ajouts',
  'Added to favourites': 'Ajoutée aux favoris',
  'Removed from favourites': 'Retirée des favoris',
  'Informations': 'Informations',
  'Remove from the list': 'Retirer de la liste',
  'Removed from the list': 'Retirée de la liste',
  'Close software': 'Fermer le logiciel',
  'Close software?': 'Fermer le logiciel ?',
  'Close and start': 'Fermer et démarrer',
  'The running software could not be closed.':
      'Le logiciel en cours n’a pas pu être fermé.',
  'Source': 'Source',
  'Local': 'Locale',
  'Other': 'Autre',
  'Type': 'Type',
  'Native': 'Natif',
  'X11 window': 'Fenêtre X11',
  'Profile': 'Profil',
  'Name': 'Nom',
  'Picture': 'Image de profil',
  'Choose a picture…': 'Choisir une image…',
  'Choose a picture': 'Choisir une image',
  'Browse': 'Parcourir',
  'Choose': 'Choisir',
  'No pictures': 'Aucune image',
  'Coral': 'Corail',
  'Amber': 'Ambre',
  'Pink': 'Rose',
  'Critical': 'Critique',
  'Low': 'Faible',
  'Normal': 'Normale',
  'High': 'Élevée',
  'Full': 'Pleine',
  'Battery': 'Batterie',
  'Desktop': 'Bureau',
  'Dock': 'Dock',
  'Desktop button': 'Bouton Bureau',
  'Could not switch to the desktop': 'Impossible de passer au Bureau',
  'Pausable': 'Pausable',
  'Realtime session': 'Session temps réel',
  'Background': 'Arrière-plan',
  'Command': 'Commande',
  'Identifier': 'Identifiant',
  'Sound effects': 'Effets sonores',
  'Press a button or combo': 'Appuyez sur un bouton ou une combinaison',
  'The next gesture will become your Guide button.':
      'Le prochain geste deviendra votre bouton Guide.',
  'Cancel': 'Annuler',
  'Volume': 'Volume',
  'Orange': 'Orange',
  'Cyan': 'Cyan',
  'Games': 'Jeux',
  'Game folders': 'Dossiers de jeux',
  'Detected games': 'Jeux détectés',
  'Scan folders again': 'Analyser à nouveau',
  'Scan now': 'Analyser',
  'Scanning…': 'Analyse…',
  'Windows games (.exe)': 'Jeux Windows (.exe)',
  'Disabled': 'Désactivés',
  'Add a folder…': 'Ajouter un dossier…',
  'Use this folder': 'Utiliser ce dossier',
  'Choose a folder': 'Choisir un dossier',
  'Locations': 'Emplacements',
  'No subfolders': 'Aucun sous-dossier',
  'Remove': 'Retirer',
  'Added applications': 'Applications ajoutées',
  'Add an application…': 'Ajouter une application…',
  'Choose an application': 'Choisir une application',
  'No applications': 'Aucune application',
  'Edit': 'Modifier',
  'Changes are saved at once.': 'Les modifications sont enregistrées aussitôt.',
  'Image': 'Image',
  'No image': 'Sans image',
  'Pauses it': 'Met en pause',
  'Keeps running': 'Laisse tourner',
  'In the background': 'Arrière-plan',
  'Full screen': 'Plein écran',
  'Remove this application': 'Retirer cette application',
  'Application updated': 'Application modifiée',
  'Every application added here gets a tile on the home screen.':
      'Chaque application ajoutée ici a sa tuile sur l’accueil.',
  'Application added': 'Application ajoutée',
  'Application removed': 'Application retirée',
  'Application already added': 'Application déjà ajoutée',
  'Could not add the application': 'Impossible d’ajouter l’application',
  'Not a launchable desktop entry': 'Entrée .desktop non lançable',
  'Every game found in these folders gets a tile on the home screen.':
      'Chaque jeu trouvé dans ces dossiers a sa tuile sur l’accueil.',
  'Game folders are not supported on this platform':
      'Les dossiers de jeux ne sont pas pris en charge sur cette plateforme',
  // Toasts.
  'Input error': 'Erreur d’entrée',
  'Controller access denied. Add your user to the "input" group, then log in again.':
      'Accès à la manette refusé. Ajoutez votre utilisateur au groupe « input », puis reconnectez-vous.',
  'The controller device disappeared or its driver is unavailable.':
      'La manette a disparu ou son pilote est indisponible.',
  'Input device error. Check the controller driver (xpadneo on Linux).':
      'Erreur de périphérique d’entrée. Vérifiez le pilote de la manette (xpadneo sous Linux).',
  'No controllers detected.': 'Aucune manette détectée.',
  'Cannot launch: Compositor unavailable.':
      'Lancement impossible : compositeur indisponible.',
  'Could not run the power action':
      'Impossible d’exécuter l’action d’alimentation',
  'Guide button reassigned.': 'Bouton Guide réassigné.',
  'Guide set to': 'Bouton Guide',
  'Guide learned but could not be saved':
      'Bouton Guide appris mais non enregistré',
  'Could not save setting': 'Impossible d’enregistrer le réglage',
  'Folder added': 'Dossier ajouté',
  'Folder removed': 'Dossier retiré',
  'Folder already added': 'Dossier déjà ajouté',
  'Could not open the folder': 'Impossible d’ouvrir le dossier',
  'Add a game folder first': 'Ajoutez d’abord un dossier de jeux',
  'Scanning game folders…': 'Analyse des dossiers de jeux…',
  'Could not scan the game folders':
      'Impossible d’analyser les dossiers de jeux',
};
