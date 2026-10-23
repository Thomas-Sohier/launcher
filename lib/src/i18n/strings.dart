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
  String labelled(String label, Object value) =>
      '${text(label)}${isFrench ? ' :' : ':'} $value';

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
  'System Settings': 'Paramètres système',
  'Language': 'Langue',
  'Automatic': 'Automatique',
  'French': 'Français',
  'English': 'Anglais',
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
  'Home': 'Accueil',
  'Folder organisation': 'Organisation en dossiers',
  'Tile order': 'Ordre des tuiles',
  'Tiles per row': 'Tuiles par rangée',
  'Interface size': 'Taille de l’interface',
  'Adjust': 'Ajuster',
  'Discover Sunshine host': 'Rechercher un hôte Sunshine',
  'Scan network': 'Analyser le réseau',
  'Host': 'Hôte',
  'Input': 'Entrées',
  'Advanced': 'Avancé',
  'Launching': 'Lancement',
  'Starting…': 'Démarrage…',
  'Verbose': 'Verbeux',
  'Debug': 'Débogage',
  'Pair with host': 'Associer l’hôte',
  'Show PIN': 'Afficher le PIN',
  'Application': 'Application',
  'Refresh applications': 'Actualiser les applications',
  'Refresh now': 'Actualiser maintenant',
  'Refresh': 'Actualiser',
  'Stream quality': 'Qualité du stream',
  'Rotation': 'Rotation',
  'WAN optimisation': 'Optimisation WAN',
  'Host local audio': 'Audio local sur l’hôte',
  'Surround': 'Surround',
  'Allow game settings': 'Autoriser les réglages du jeu',
  'Allow unsupported modes': 'Autoriser les modes non supportés',
  'Quit remote app after stream':
      'Fermer l’application distante après le stream',
  'View only': 'Lecture seule',
  'Gamepad mouse emulation': 'Émulation souris à la manette',
  'Windowed': 'Fenêtré',
  'Platform': 'Plateforme',
  'Logs': 'Journaux',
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
  'Not configured': 'Non configuré',
  'Loading…': 'Chargement…',
  'On': 'Oui',
  'Off': 'Non',
  'None': 'Aucun',
  'Both': 'Les deux',
  'Local PC': 'PC local',
  'Square': 'Carré',
  'Custom': 'Personnalisé',
  'Blue': 'Bleu',
  'Purple': 'Violet',
  'Green': 'Vert',
  'Red': 'Rouge',
  'Codec': 'Codec',
  'HDR': 'HDR',
  'Paused': 'En pause',
  'Paused for': 'En pause depuis',
  'Confirm': 'Confirmer',
  'Yes, shut down': 'Oui, éteindre',
  'Yes, restart': 'Oui, redémarrer',
  'The machine will shut down. The launcher follows.':
      'La machine va s’éteindre. Le launcher s’arrête avec elle.',
  'The machine will restart. The launcher follows.':
      'La machine va redémarrer. Le launcher repart avec elle.',
  'Active stream': 'Stream actif',
  'Session active': 'Session active',
  'Resume': 'Reprendre',
  'Return to stream': 'Retour au stream',
  'Return to home': 'Retour à l’accueil',
  'Quit': 'Quitter',
  'Disconnect': 'Déconnecter',
  'Settings': 'Paramètres',
  'No apps configured': 'Aucune application configurée',
  'Change': 'Modifier',
  'Select': 'Sélectionner',
  'Back': 'Retour',
  'Close': 'Fermer',
  'Start': 'Démarrer',
  'Open': 'Ouvrir',
  'Power': 'Alimentation',
  'Power options': 'Options d’alimentation',
  'Sleep': 'Veille',
  'Restart': 'Redémarrer',
  'Power off': 'Éteindre',
  'Options': 'Options',
  'Favorites': 'Favoris',
  'All software': 'Tous les logiciels',
  'Sort': 'Tri',
  'Last launched': 'Dernier lancement',
  'Title': 'Titre',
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
  'Enter this PIN in Sunshine': 'Saisissez ce PIN dans Sunshine',
  'Waiting for the host…': 'En attente de l’hôte…',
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
  'Every game found in these folders gets a tile on the home screen.':
      'Chaque jeu trouvé dans ces dossiers a sa tuile sur l’accueil.',
  'Game folders are not supported on this platform':
      'Les dossiers de jeux ne sont pas pris en charge sur cette plateforme',
  // Toasts.
  'Input error': 'Erreur d’entrée',
  'No controllers detected.': 'Aucune manette détectée.',
  'Cannot launch: Sway IPC unavailable.':
      'Lancement impossible : IPC Sway indisponible.',
  'Could not run the power action':
      'Impossible d’exécuter l’action d’alimentation',
  'Guide button reassigned.': 'Bouton Guide réassigné.',
  'Guide set to': 'Bouton Guide',
  'Guide learned but could not be saved':
      'Bouton Guide appris mais non enregistré',
  'Could not save setting': 'Impossible d’enregistrer le réglage',
  'Refreshing Moonlight applications…':
      'Actualisation des applications Moonlight…',
  'Searching for Sunshine…': 'Recherche de Sunshine…',
  'No Sunshine host found': 'Aucun hôte Sunshine trouvé',
  'Sunshine host found': 'Hôte Sunshine trouvé',
  'Moonlight discovery failed': 'Échec de la recherche Moonlight',
  'Discover or select a Sunshine host first':
      'Recherchez ou sélectionnez d’abord un hôte Sunshine',
  'Moonlight paired successfully': 'Moonlight associé',
  'Moonlight pairing failed': 'Échec de l’association Moonlight',
  'Add a host to moonlight.toml first':
      'Ajoutez d’abord un hôte dans moonlight.toml',
  'Moonlight host': 'Hôte Moonlight',
  'Could not save Moonlight host': 'Impossible d’enregistrer l’hôte Moonlight',
  'Could not save Moonlight profile':
      'Impossible d’enregistrer le profil Moonlight',
  'Select a Sunshine host first': 'Sélectionnez d’abord un hôte Sunshine',
  'Moonlight application': 'Application Moonlight',
  'Could not load applications': 'Impossible de charger les applications',
  'Moonlight option updated': 'Option Moonlight mise à jour',
  'Could not save Moonlight option':
      'Impossible d’enregistrer l’option Moonlight',
  'Folder added': 'Dossier ajouté',
  'Folder removed': 'Dossier retiré',
  'Folder already added': 'Dossier déjà ajouté',
  'Could not open the folder': 'Impossible d’ouvrir le dossier',
  'Add a game folder first': 'Ajoutez d’abord un dossier de jeux',
  'Scanning game folders…': 'Analyse des dossiers de jeux…',
  'Could not scan the game folders':
      'Impossible d’analyser les dossiers de jeux',
};
