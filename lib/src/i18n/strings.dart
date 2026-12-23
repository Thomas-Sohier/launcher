import 'dart:io';
import 'dart:ui' show Size;

import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';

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

  /// The virtual keyboard's A button (« Type » alone is a kind of file).
  String get typeAction => isFrench ? 'Saisir' : 'Type';

  /// `Label: value`, with the French space before the colon.
  /// The custom performance mode, short enough for a segment.
  String get customModeShort => isFrench ? 'Perso' : 'Custom';

  String labelled(String label, Object value) =>
      '${text(label)}${isFrench ? ' :' : ':'} $value';

  /// The short message of a lifecycle failure; its detail is in the log.
  String lifecycleError(LifecycleError error) {
    final t = error.title;
    final (english, french) = switch (error.kind) {
      LifecycleErrorKind.launchFailed => (
        'Could not start “$t”.',
        'Impossible de démarrer « $t ».',
      ),
      LifecycleErrorKind.noWindow => (
        '“$t” did not open a window.',
        '« $t » n’a pas ouvert de fenêtre.',
      ),
      LifecycleErrorKind.steamElsewhere => (
        'Steam is open on the desktop: close it to launch this game.',
        'Steam est ouvert sur le Bureau : fermez-le pour lancer ce jeu.',
      ),
      LifecycleErrorKind.steamNotStarted => (
        'Steam did not start the game.',
        'Steam n’a pas démarré le jeu.',
      ),
      LifecycleErrorKind.alreadyRunning => (
        'Another application is already running.',
        'Une autre application est déjà lancée.',
      ),
      LifecycleErrorKind.guideUnavailable => (
        'Could not open the Guide menu.',
        'Impossible d’ouvrir le menu Guide.',
      ),
      LifecycleErrorKind.quickMenuUnavailable => (
        'Could not open the quick menu.',
        'Impossible d’ouvrir le menu rapide.',
      ),
      LifecycleErrorKind.quickMenuStuck => (
        'Could not close the quick menu.',
        'Impossible de fermer le menu rapide.',
      ),
      LifecycleErrorKind.retainFailed => (
        'Could not return to the home screen.',
        'Impossible de revenir à l’accueil.',
      ),
      LifecycleErrorKind.returnFailed => (
        'Could not return to “$t”.',
        'Impossible de revenir à « $t ».',
      ),
      LifecycleErrorKind.pauseFailed => (
        'Could not pause “$t”.',
        'Impossible de mettre « $t » en pause.',
      ),
      LifecycleErrorKind.closeFailed => (
        'Could not close “$t” properly.',
        'Impossible de fermer « $t » correctement.',
      ),
      LifecycleErrorKind.appStopped => (
        '“$t” stopped unexpectedly.',
        '« $t » s’est arrêté de façon inattendue.',
      ),
      LifecycleErrorKind.followFailed => (
        'Lost track of “$t”.',
        'Le suivi de « $t » est perdu.',
      ),
      LifecycleErrorKind.displayFailed => (
        'Could not display “$t”.',
        'Impossible d’afficher « $t ».',
      ),
      LifecycleErrorKind.cleanupFailed => (
        'Something went wrong while closing “$t”.',
        'Un problème est survenu à la fermeture de « $t ».',
      ),
      LifecycleErrorKind.inputStuck => (
        'The controller could not be released.',
        'La manette n’a pas pu être libérée.',
      ),
      LifecycleErrorKind.homeUnavailable => (
        'Could not show the home screen.',
        'Impossible d’afficher l’accueil.',
      ),
      LifecycleErrorKind.pausedSessionLost => (
        'The game left paused could not be resumed.',
        'Le jeu resté en pause n’a pas pu être repris.',
      ),
      LifecycleErrorKind.pausedSessionResumed => (
        'The game left paused has been resumed.',
        'Le jeu resté en pause a été repris.',
      ),
    };
    return isFrench ? french : english;
  }

  /// `‹ filter · count ›` in the "All software" grid.
  String filterLabel(String filter, int count) =>
      '‹ ${text(filter)} · $count ›';

  /// French guillemets (`« text »`) or English typographic quotes (`“text”`).
  String quoted(String value) => isFrench ? '« $value »' : '“$value”';

  /// The Guide row: a verb, where the Power menu's "Sleep" is a noun.
  String get sleepAction => isFrench ? 'Mettre en veille' : 'Sleep';

  /// The input backend cannot learn a binding (InputService.canLearn).
  String get cannotLearnGuide =>
      text('This controller cannot reassign the Guide button.');

  String applicationCount(int count) => isFrench
      ? '$count application${count > 1 ? 's' : ''}'
      : '$count application${count == 1 ? '' : 's'}';

  String removedApplicationNote(String name) => isFrench
      ? '« $name » n’aura plus de tuile à l’accueil. Le fichier n’est pas '
            'supprimé.'
      : '“$name” loses its tile on the home screen. The file is not deleted.';

  String removedFolderNote(String folder) => isFrench
      ? 'Les jeux de « $folder » quittent l’accueil. Aucun fichier n’est '
            'supprimé.'
      : 'The games of “$folder” leave the home screen. No file is deleted.';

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
  'Invalid configuration, defaults used':
      'Configuration invalide, valeurs par défaut utilisées',
  'Show hidden folders': 'Afficher les dossiers cachés',
  'Hide hidden folders': 'Masquer les dossiers cachés',
  'This controller cannot reassign the Guide button.':
      'Le bouton Guide ne peut pas être réassigné sur cette manette.',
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
  'Charge limit': 'Limite de charge',
  'Stops before 100 % to spare the battery':
      'S’arrête avant 100 % pour préserver la batterie',
  'Could not change the charge limit':
      'Impossible de changer la limite de charge',
  'The charge limit is not available on this machine':
      'La limite de charge n’est pas disponible sur cette machine',
  'Idle time on the home screen; the machine stays awake':
      'Inactivité à l’accueil ; la machine ne se met pas en veille',
  'steamos-manager is not available': 'steamos-manager est indisponible',
  'System Settings': 'Paramètres système',
  'System': 'Système',
  'Language': 'Langue',
  'Automatic': 'Automatique',
  'French': 'Français',
  'English': 'Anglais',
  'Library': 'Bibliothèque',
  'Audio': 'Audio',
  'Sources': 'Sources',
  'Local folders': 'Dossiers locaux',
  'Grid': 'Grille',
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
  'Animations': 'Animations',
  'Adjust': 'Ajuster',
  'Launching': 'Lancement',
  'Starting…': 'Démarrage…',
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
  'InputPlumber: the controller could not be restored':
      'InputPlumber : manette non reprise après son redémarrage',
  'Applications': 'Applications',
  'Installed applications': 'Applications installées',
  'Steam games': 'Jeux Steam',
  'Close Steam after the game': 'Fermer Steam après la partie',
  'What is it for?': 'À quoi ça sert ?',
  'Not installed': 'Non installé',
  'Detected': 'Détecté',
  'Graphics': 'Graphismes',
  'Help': 'Aide',
  'Add to the quick menu': 'Ajouter au menu rapide',
  'Remove from the quick menu': 'Retirer du menu rapide',
  'Added to the quick menu': 'Ajouté au menu rapide',
  'Removed from the quick menu': 'Retiré du menu rapide',
  'In the quick menu': 'Dans le menu rapide',
  'Can be changed while playing.': 'Peut se changer en cours de partie.',
  'Applies the next time a game starts.':
      'S’applique au prochain démarrage d’un jeu.',
  'Applies the next time it starts': 'S’applique à son prochain démarrage',
  'The MAKO profile could not be written':
      'Le profil MAKO n’a pas pu être écrit',
  'Replace FSR 3.1 with FSR 4': 'Remplacer FSR 3.1 par FSR 4',
  'In Windows games that offer FSR 3.1':
      'Dans les jeux Windows qui proposent FSR 3.1',
  'Proton downloads the FSR 4 library and hands it to the game in place of its own FSR 3.1.':
      'Proton télécharge la bibliothèque FSR 4 et la donne au jeu à la place de son propre FSR 3.1.',
  'Then turn FSR on in the game’s own graphics settings: a game without FSR 3.1 does not change.':
      'Activez ensuite FSR dans les réglages graphiques du jeu : un jeu sans FSR 3.1 ne change pas.',
  'Show the FSR indicator': 'Afficher l’indicateur FSR',
  'A mark in the game tells which version is running':
      'Un repère dans le jeu indique la version utilisée',
  'FSR writes its version in a corner of the picture: the simplest way to check that FSR 4 really is running.':
      'FSR écrit sa version dans un coin de l’image : le moyen le plus simple de vérifier que FSR 4 est bien actif.',
  'Turn it off once you have checked.':
      'À couper une fois la vérification faite.',
  'The game draws a smaller picture and FSR 4 rebuilds it at the size of the screen: a sharper picture than FSR 3.1, or more frames for the same picture.':
      'Le jeu dessine une image plus petite et FSR 4 la reconstruit à la taille de l’écran : une image plus nette qu’avec FSR 3.1, ou plus d’images par seconde à qualité égale.',
  'It covers the Windows games of your folders and those added by hand. Steam games have their own switch.':
      'Concerne les jeux Windows de vos dossiers et ceux ajoutés à la main. Les jeux Steam ont leur propre interrupteur.',
  'FSR 4 goes through umu-run: install it, then write exe_runner = "umu-run" in config.toml.':
      'FSR 4 passe par umu-run : installez-le, puis écrivez exe_runner = "umu-run" dans config.toml.',
  'Not set up': 'Non configuré',
  'Not available here': 'Non disponible ici',
  'Only for Windows games': 'Jeux Windows seulement',
  'Off for Steam games': 'Coupé pour les jeux Steam',
  'Choose GE-Proton for this game in Steam':
      'Choisir GE-Proton pour ce jeu dans Steam',
  'Steam is open: close it, then start the game again':
      'Steam est ouvert : fermez-le, puis relancez le jeu',
  'The launch options of this game are too complex, left as they are':
      'Options de lancement trop complexes, laissées telles quelles',
  'The launch options of this game could not be written':
      'Les options de lancement du jeu n’ont pas pu être écrites',
  'Steam did not keep the launch option':
      'Steam n’a pas gardé l’option de lancement',
  'MAKO in Steam games': 'MAKO dans les jeux Steam',
  'FSR 4 in Steam games': 'FSR 4 dans les jeux Steam',
  'Better chosen game by game, from the quick menu':
      'À choisir plutôt jeu par jeu, depuis le menu rapide',
  'Those that use GE-Proton': 'Ceux qui utilisent GE-Proton',
  'Choose GE-Proton in Steam: properties of the game, Compatibility.':
      'Choisissez GE-Proton dans Steam : propriétés du jeu, Compatibilité.',
  'The launcher adds one command to the launch options of the game, before your own. It writes it when Steam is closed, after a copy of the file.':
      'Le launcher ajoute une commande aux options de lancement du jeu, sans toucher aux vôtres. Il l’écrit quand Steam est fermé, après une copie du fichier.',
  'Avoid it in online games: an anti-cheat may reject what is loaded into the game. Added to the quick menu, the setting can be changed for one game.':
      'À éviter dans les jeux en ligne : un anti-triche peut refuser ce qui est chargé dans le jeu. Ajouté au menu rapide, le réglage se change pour un seul jeu.',
  'Not for this application': 'Pas pour cette application',
  'Off for Flatpak applications': 'Coupé pour les applications Flatpak',
  'MAKO’s Flatpak extension is not installed':
      'Extension Flatpak de MAKO non installée',
  'MAKO’s Flatpak extension has another version':
      'Extension Flatpak de MAKO d’une autre version',
  'Flatpak applications too': 'Aussi dans les applications Flatpak',
  'Flatpak games and emulators': 'Jeux et émulateurs installés par Flatpak',
  'A Flatpak application is isolated: it needs MAKO’s own extension, of the same version as its runtime (24.08, 25.08…).':
      'Une application Flatpak est isolée : il lui faut l’extension de MAKO, de la même version que son runtime (24.08, 25.08…).',
  'Every Flatpak application started from here is then concerned, not only games. Added to the quick menu, the setting can be changed for one game.':
      'Toutes les applications Flatpak lancées d’ici sont alors concernées, pas seulement les jeux. Ajouté au menu rapide, le réglage se change pour un seul jeu.',
  'Not installed: download “MAKO-Renderer-…-flatpaks” from MAKO’s page, then install the version of your applications’ runtime.':
      'Non installé : téléchargez « MAKO-Renderer-…-flatpaks » sur la page de MAKO, puis installez la version du runtime de vos applications.',
  'Load MAKO in games': 'Charger MAKO dans les jeux',
  'Needed before the game starts; the rest changes while playing':
      'À activer avant de lancer le jeu ; le reste se règle en jouant',
  'MAKO has to be in place when the game starts. Once it is, frame generation can be changed, paused and resumed without leaving the game.':
      'MAKO doit être en place au démarrage du jeu. Ensuite, la génération d’images se règle, se coupe et se reprend sans quitter la partie.',
  'Frame generation': 'Génération d’images',
  'A frame rate to reach, or a fixed multiplier':
      'Un nombre d’images à atteindre, ou un multiplicateur fixe',
  'A target (60, 90, 120 FPS or the screen’s rate): MAKO varies the frames it adds to reach it, up to ×3. For an even motion the game draws at most half of the target: 60 frames for 120.':
      'Une cible (60, 90, 120 FPS ou la fréquence de l’écran) : MAKO dose les images ajoutées pour l’atteindre, jusqu’à ×3. Pour un mouvement régulier, le jeu dessine au plus la moitié de la cible : 60 images pour 120.',
  'A multiplier (×2, ×3, ×4): every frame of the game gives that many on screen. ×2 is the most reliable start.':
      'Un multiplicateur (×2, ×3, ×4) : chaque image du jeu en donne autant à l’écran. ×2 est le plus sûr pour commencer.',
  'The frame rate limit of the quick menu counts generated frames: at ×2 with a limit of 60, the game draws 30.':
      'La limite d’images du menu rapide compte les images générées : en ×2 avec une limite de 60, le jeu en dessine 30.',
  'Screen rate': 'Celle de l’écran',
  '60 FPS': '60 FPS',
  '90 FPS': '90 FPS',
  '120 FPS': '120 FPS',
  '144 FPS': '144 FPS',
  'Generation quality': 'Qualité de génération',
  'Fewer artefacts, or less work for the GPU':
      'Moins de défauts, ou moins de travail pour le GPU',
  'Quality reduces the artefacts of fast turns. Performance leaves more of the GPU to the game.':
      'Qualité réduit les défauts dans les mouvements rapides. Performance laisse davantage de GPU au jeu.',
  'Quality': 'Qualité',
  'Extra performance': 'Performance +',
  'MAKO readings': 'Mesures de MAKO',
  'Drawn and generated frames, over the game':
      'Images dessinées et générées, par-dessus le jeu',
  'Shows separately the frames drawn by the game and those MAKO adds. Useful to check that generation works.':
      'Montre séparément les images dessinées par le jeu et celles que MAKO ajoute. Utile pour vérifier que la génération fonctionne.',
  'MAKO adds computed frames between those the game draws. Motion looks smoother, for some GPU power and a little more input lag.':
      'MAKO ajoute des images calculées entre celles que le jeu dessine. Le mouvement paraît plus fluide, contre un peu de puissance GPU et de latence.',
  'It suits a game that already holds 40 FPS or more by itself: below that, the picture shows artefacts.':
      'Convient à un jeu qui tient déjà 40 FPS ou plus tout seul : en dessous, l’image montre des défauts.',
  'It covers the games of your folders, those added by hand and emulators, if they use Vulkan (to choose in the emulator; Windows games do). Steam and Flatpak have their own switch.':
      'Concerne les jeux de vos dossiers, ceux ajoutés à la main et les émulateurs, s’ils utilisent Vulkan (à choisir dans l’émulateur ; les jeux Windows l’utilisent). Steam et Flatpak ont leur propre interrupteur.',
  'Not installed: in Desktop mode, run the MAKO Renderer installer (mako-fg.app), then come back here.':
      'Non installé : en mode Bureau, lancez l’installeur MAKO Renderer (mako-fg.app), puis revenez ici.',
  'If a game no longer starts, turn this off before starting it again.':
      'Si un jeu ne démarre plus, coupez ce réglage ici avant de le relancer.',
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
  'CPU': 'Processeur',
  'of total': 'du total',
  'Memory': 'Mémoire',
  'MB': 'Mo',
  'GB': 'Go',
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
  'Favorite': 'Favori',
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
  'Native': 'Natif',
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
  'Effect volume': 'Volume des effets',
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
  // Settings › Applications, game folders and their sub-pages.
  'Add': 'Ajouter',
  'Clear': 'Effacer',
  'Not set': 'Non renseigné',
  'Identity': 'Identité',
  'Launch': 'Lancement',
  'Behaviour': 'Comportement',
  'Removal': 'Retrait',
  'Subtitle': 'Sous-titre',
  'Badge': 'Badge',
  'File': 'Fichier',
  'Arguments': 'Arguments',
  'Working folder': 'Dossier de travail',
  'While the Guide menu is open': 'Pendant le menu Guide',
  'Second line under the name of the tile':
      'Seconde ligne sous le nom de la tuile',
  'A few letters shown on the tile': 'Quelques lettres affichées sur la tuile',
  'Another file also replaces the name, command and folder':
      'Un autre fichier remplace aussi le nom, la commande et le dossier',
  'The program that is started': 'Le programme qui est démarré',
  'Separated by spaces; "quotes" keep spaces in one':
      'Séparés par des espaces ; des "guillemets" en gardent dans un seul',
  'Folder the program is started from':
      'Dossier depuis lequel le programme démarre',
  'Sway only: the game session is always full screen':
      'Sway seulement : la session de jeu est toujours en plein écran',
  'What the Guide button does while this application runs':
      'Ce que fait le bouton Guide pendant que l’application tourne',
  'Pause it (games), keep it shown (streaming) or let it play (music)':
      'La geler (jeux), la garder affichée (streaming) ou la laisser jouer (musique)',
  'Its tile goes away; the file is not deleted':
      'Sa tuile disparaît ; le fichier n’est pas supprimé',
  'Opens the Guide menu': 'Ouvre le menu Guide',
  'Goes to the home screen': 'Revient à l’accueil',
  'Closes it': 'La ferme',
  'Pauses it': 'La met en pause',
  'Keeps it on screen': 'La laisse affichée',
  'Lets it play behind': 'La laisse jouer derrière',
  'Unclosed quote: nothing was saved':
      'Guillemet non fermé : rien n’a été enregistré',
  'No application added yet': 'Aucune application ajoutée',
  'Pick a program or a .desktop file: it gets its own tile on the home screen.':
      'Choisissez un programme ou un fichier .desktop : il aura sa tuile à l’accueil.',
  'Remove this application?': 'Retirer cette application ?',
  'Remove this folder?': 'Retirer ce dossier ?',
  'Yes, remove': 'Oui, retirer',
  'Add an application…': 'Ajouter une application…',
  'Choose an application': 'Choisir une application',
  'No applications': 'Aucune application',
  'Edit': 'Modifier',
  'Image': 'Image',
  'No image': 'Sans image',
  'Full screen': 'Plein écran',
  'Remove this application': 'Retirer cette application',
  'Application updated': 'Application modifiée',
  'Application added': 'Application ajoutée',
  'Application removed': 'Application retirée',
  'Application already added': 'Application déjà ajoutée',
  'Could not add the application': 'Impossible d’ajouter l’application',
  'Not a launchable desktop entry': 'Entrée .desktop non lançable',
  'Every game found in these folders gets a tile on the home screen.':
      'Chaque jeu trouvé dans ces dossiers a sa tuile sur l’accueil.',
  'Game folders are not supported on this platform':
      'Les dossiers de jeux ne sont pas pris en charge sur cette plateforme',
  // Virtual keyboard.
  'Delete': 'Effacer',
  'Space': 'Espace',
  'Cursor': 'Curseur',
  'Symbols': 'Symboles',
  'Letters': 'Lettres',
  'Shift': 'Majuscules',
  'Cursor left': 'Curseur à gauche',
  'Cursor right': 'Curseur à droite',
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
  'Search': 'Recherche',
  'Sort': 'Tri',
  'Search library': 'Rechercher dans la bibliothèque',
  'Title': 'Titre',
  'Recent': 'Récent',
  'No matching applications': 'Aucune application correspondante',
  'Press A again to enable Airplane mode (turns off Bluetooth)':
      'Appuyez à nouveau sur A pour activer le mode avion (coupe le Bluetooth)',
};
