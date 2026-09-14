import 'dart:io';

/// Lightweight system-locale translation used by the kiosk UI.
/// French and English are supported; every other locale falls back to English.
String _configuredLanguage = 'auto';

void configureLanguage(String language) {
  _configuredLanguage =
      const {'auto', 'fr', 'en'}.contains(language) ? language : 'auto';
}

String get configuredLanguage => _configuredLanguage;
bool get isFrench =>
    _configuredLanguage == 'fr' ||
    (_configuredLanguage == 'auto' &&
        Platform.localeName.toLowerCase().startsWith('fr'));

String tr(String english) => isFrench ? (_fr[english] ?? english) : english;

const _fr = <String, String>{
  'System Settings': 'Paramètres système',
  'Language': 'Langue',
  'Automatic': 'Automatique',
  'French': 'Français',
  'English': 'Anglais',
  'Controllers': 'Manettes',
  'Guide button': 'Bouton Guide',
  'Connected controllers': 'Manettes connectées',
  'Appearance': 'Apparence',
  'Accent colour': 'Couleur d’accentuation',
  'Tile shape': 'Forme des tuiles',
  'Home screen': 'Écran d’accueil',
  'Folder organisation': 'Organisation en dossiers',
  'Discover Sunshine host': 'Rechercher un hôte Sunshine',
  'Scan network': 'Analyser le réseau',
  'Host': 'Hôte',
  'Pair with host': 'Associer l’hôte',
  'Show PIN': 'Afficher le PIN',
  'Application': 'Application',
  'Refresh applications': 'Actualiser les applications',
  'Refresh now': 'Actualiser maintenant',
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
  'Press a button or combo': 'Appuyez sur un bouton ou une combinaison',
  'The next gesture will become your Guide button.':
      'Le prochain geste deviendra votre bouton Guide.',
  'Cancel': 'Annuler',
  'Enter this PIN in Sunshine': 'Saisissez ce PIN dans Sunshine',
  'Waiting for the host…': 'En attente de l’hôte…',
};
