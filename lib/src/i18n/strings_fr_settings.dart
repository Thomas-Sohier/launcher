part of 'strings.dart';

const _frSettings = <String, String>{
  // Settings sidebar zones & reorganized categories / sections / sub-menus.
  'Interface': 'Interface',
  'Games & apps': 'Jeux et apps',
  'Hardware & power': 'Matériel et énergie',
  'Layout': 'Disposition',
  'Grid density': 'Densité de grille',
  'Automatic sources': 'Sources automatiques',
  'Devices': 'Périphériques',
  'Feedback & lighting': 'Retour haptique et éclairage',
  'Power & display': 'Énergie et écran',
  'Device': 'Appareil',
  'System information': 'Informations système',
  // FPS limit vs screen refresh rate.
  'Screen refresh rate': 'Fréquence d’écran',
  'Caps how many frames per second the game outputs (Gamescope frame limiter).':
      'Plafonne le nombre d’images par seconde produites par le jeu (limiteur Gamescope).',
  'A lower cap saves battery, lowers heat and smooths out uneven frame times. When MAKO frame generation is on, this limit counts generated frames too.':
      'Une limite plus basse économise la batterie, chauffe moins et stabilise le frame pacing. Quand MAKO est actif, cette limite compte aussi les images générées.',
  'Sets the physical refresh rate of the screen in Hz (for example 60 Hz or 144 Hz).':
      'Règle le taux de rafraîchissement physique de la dalle en Hz (ex. 60 Hz ou 144 Hz).',
  'This is separate from the FPS limit: motion is smoothest at a multiple of it, for example 60 Hz for 30 or 60 FPS, 144 Hz for 48 or 72 FPS.':
      'Elle est distincte de la limite d’images : le mouvement est le plus fluide à un multiple de celle-ci, par exemple 60 Hz pour 30 ou 60 FPS, 144 Hz pour 48 ou 72 FPS.',
  'On battery, prefer 60 Hz: the screen draws less.':
      'Sur batterie, préférez 60 Hz : l’écran consomme moins.',
  'The screen follows the limit. Where a faster rate is needed it is shown next to the limit, for example 48 FPS · 144 Hz: on battery, 30 or 60 FPS cost less.':
      'L’écran suit la limite. Quand elle demande une fréquence plus rapide, celle-ci s’affiche à côté, par exemple 48 FPS · 144 Hz : sur batterie, 30 ou 60 FPS coûtent moins.',
  'Upscaler': 'Mise à l’échelle',
  'Temporal upscaler used by OptiScaler':
      'Upscaler temporel utilisé par OptiScaler',
  'Chooses which upscaler OptiScaler runs when a game exposes DLSS, FSR or XeSS inputs (or via Luma in older games like Prey).':
      'Choisit l’upscaler exécuté par OptiScaler quand un jeu expose DLSS, FSR ou XeSS (ou via Luma sur d’anciens jeux comme Prey).',
  'FSR 3.1 runs natively in DX11 and is the best default on AMD handhelds. FSR 3.1 (DX12) bridges through DX11on12 to allow FSR 4 on supported GPUs.':
      'FSR 3.1 tourne nativement en DX11 (meilleur choix par défaut sur console AMD). FSR 3.1 (DX12) passe par DX11on12 pour permettre FSR 4 sur les GPU compatibles.',
  'Set the target resolution in the game and keep Gamescope’s scaling filter on Smooth (Linear), so two upscalers do not stack.':
      'Réglez la résolution cible dans le jeu et laissez le filtre gamescope sur Lisse (Linéaire), pour ne pas cumuler deux upscalers.',
  'Unlike Gamescope’s FSR filter (which expects a low in-game resolution), leave Gamescope’s scaling filter on Smooth (Linear) so you do not stack two upscalers.':
      'Contrairement au filtre FSR de gamescope (qui demande une résolution basse dans le jeu), laissez le filtre gamescope sur Lisse (Linéaire) pour ne pas cumuler deux upscalers.',
  'FSR 3.1': 'FSR 3.1',
  'FSR 3.1 (DX12)': 'FSR 3.1 (DX12)',
  'FSR 2.2': 'FSR 2.2',
  'XeSS': 'XeSS',
  'DLSS': 'DLSS',
  'OptiScaler sharpness': 'Netteté OptiScaler',
  'Edge sharpening after upscaling': 'Accentuation après upscaling',
  'Overrides OptiScaler’s RCAS sharpening pass. Leave on Automatic to follow the game or OptiScaler.ini.':
      'Remplace la netteté RCAS d’OptiScaler. Laissez sur Automatique pour suivre le jeu ou OptiScaler.ini.',
  '20 %': '20 %',
  '40 %': '40 %',
  '60 %': '60 %',
  '80 %': '80 %',
  '100 %': '100 %',
  'OptiScaler frame gen': 'Gén. d’images OptiScaler',
  'Built-in OptiScaler frame generation':
      'Génération d’images intégrée à OptiScaler',
  'Selects OptiScaler’s internal frame generation backend (FGType in OptiScaler.ini).':
      'Choisit le moteur de génération d’images interne d’OptiScaler (FGType dans OptiScaler.ini).',
  'Leave this off (No FG or Automatic) when MAKO frame generation is enabled to avoid stacking two frame generators.':
      'Laissez sur Désactivée (Sans FG ou Automatique) quand MAKO est actif pour ne pas cumuler deux générateurs d’images.',
  'No FG': 'Sans FG',
  'OptiFG': 'OptiFG',
  'Nukem’s': 'Nukem’s',
  'Output scaling': 'Mise à l’échelle sortie',
  'Post-upscale output resolution multiplier':
      'Multiplicateur de résolution après upscaling',
  'Scales the image after upscaling before sending it to the game window (OutputScaling in OptiScaler.ini).':
      'Redimensionne l’image après upscaling avant l’envoi à la fenêtre du jeu (OutputScaling dans OptiScaler.ini).',
  'Leave on Automatic or Off unless you intentionally want supersampling or downsampling after FSR 3.1.':
      'Laissez sur Automatique ou Désactivé sauf si vous souhaitez volontairement du supersampling ou downsampling après FSR 3.1.',
  '1.0×': '1,0×',
  '1.25×': '1,25×',
  '1.5×': '1,5×',
  '1.75×': '1,75×',
  '2.0×': '2,0×',
  'CAS sharpening': 'Netteté CAS',
  'Contrast Adaptive Sharpening pass': 'Passe Contrast Adaptive Sharpening',
  'Enables or disables OptiScaler’s CAS pass in [CAS]. Leave on Automatic to follow OptiScaler.ini.':
      'Active ou désactive la passe CAS d’OptiScaler dans [CAS]. Laissez sur Automatique pour suivre OptiScaler.ini.',
  'Mipmap bias': 'Biais mipmap',
  'Texture sharpness bias override': 'Forcer le biais de netteté des textures',
  'Adjusts texture mipmap LOD bias to keep textures crisp when rendering at a lower internal resolution (negative values are sharper).':
      'Ajuste le biais LOD des textures pour les garder nettes à plus basse résolution interne (valeurs négatives = plus nettes).',
  'Leave on Automatic to let OptiScaler pick a bias matching the ratio.':
      'Laissez sur Automatique pour laisser OptiScaler choisir un biais adapté au ratio.',
  'Off (0.0)': 'Désactivé (0,0)',
  '-0.5': '-0,5',
  '-1.0': '-1,0',
  '-1.5': '-1,5',
  'OptiScaler menu': 'Menu OptiScaler',
  'In-game Insert overlay': 'Surimpression en jeu (touche Inser)',
  'Show FPS': 'Afficher les FPS',
  'In-game OptiScaler FPS counter': 'Compteur FPS OptiScaler en jeu',
  'Shows OptiScaler’s own FPS overlay inside the game so you can confirm visually that FSR 3 / OptiScaler is active.':
      'Affiche le compteur FPS d’OptiScaler en jeu pour confirmer visuellement que FSR 3 / OptiScaler est actif.',
  'Render ratio': 'Ratio de rendu',
  'Internal scaling ratio override': 'Forcer le ratio de rendu interne',
  'Overrides the upscaler’s internal render scale ratio (same setting as in OptiScaler’s Insert menu).':
      'Remplace le ratio de rendu interne de l’upscaler (même réglage que dans le menu Inser d’OptiScaler).',
  'Set your TARGET resolution in the game settings (e.g. 1920×1200 or 2560×1600): OptiScaler renders lower internally according to this ratio (e.g. 1.5× Quality) then upscales back up with a sharp HUD.':
      'Réglez votre résolution CIBLE dans les paramètres du jeu (ex. 1920×1200 ou 2560×1600) : OptiScaler rend en interne plus bas selon le ratio choisi (ex. 1,5× Qualité) puis upscale vers cette résolution tout en gardant le HUD net.',
  'Leave on Automatic to let the game or Luma choose the quality mode.':
      'Laissez sur Automatique pour laisser le jeu ou Luma choisir le mode qualité.',
  'Native AA (1.0×)': 'AA natif (1,0×)',
  'Ultra Quality (1.3×)': 'Ultra Qualité (1,3×)',
  'Quality (1.5×)': 'Qualité (1,5×)',
  'Balanced (1.7×)': 'Équilibré (1,7×)',
  'Performance (2.0×)': 'Performance (2,0×)',
  'Ultra Performance (3.0×)': 'Ultra Performance (3,0×)',
  'Controls whether the OptiScaler overlay can be opened with the Insert key inside the game.':
      'Autorise ou non l’ouverture du menu OptiScaler avec la touche Inser en jeu.',
  'Turn it off once your settings are tuned if you never use it.':
      'Coupez-le une fois vos réglages terminés si vous ne l’utilisez plus.',
  'OptiScaler replaces a game’s upscaler (DLSS, FSR, XeSS) with FSR 3.1, FSR 2.2 or XeSS. In older games such as Prey (2017), it pairs with Luma.':
      'OptiScaler remplace l’upscaler d’un jeu (DLSS, FSR, XeSS) par FSR 3.1, FSR 2.2 ou XeSS. Sur d’anciens jeux comme Prey (2017), il s’associe à Luma.',
  'Set your TARGET resolution in the game settings (for example 1920×1200 or 2560×1600): OptiScaler renders lower internally according to the chosen ratio (e.g. 1.5× Quality) then upscales while keeping the HUD sharp.':
      'Réglez votre résolution CIBLE dans les paramètres du jeu (ex. 1920×1200 ou 2560×1600) : OptiScaler rend en interne plus bas selon le ratio choisi (ex. 1,5× Qualité) puis upscale vers cette résolution tout en gardant le HUD net.',
  'OptiScaler.ini changes apply the next time the game starts. Enable “Show FPS” to confirm in-game that OptiScaler is active.':
      'Les changements d’OptiScaler.ini s’appliquent au prochain lancement du jeu. Activez « Afficher les FPS » pour confirmer en jeu qu’OptiScaler est actif.',
  'Leave OptiScaler’s own frame generation off when MAKO is enabled to avoid double frame generation.':
      'Laissez la génération d’images d’OptiScaler coupée quand MAKO est actif pour éviter un doublon.',
  'Not installed for this game: place OptiScaler (dxgi.dll and OptiScaler.ini) next to the game executable.':
      'Non installé pour ce jeu : placez OptiScaler (dxgi.dll et OptiScaler.ini) à côté de l’exécutable du jeu.',
  'OptiScaler is not installed for this game':
      'OptiScaler n’est pas installé pour ce jeu',
  'OptiScaler.ini could not be updated for this game':
      'Impossible de mettre à jour OptiScaler.ini pour ce jeu',
  'Expert settings': 'Réglages experts',
  'Frame generation · Live': 'Génération d’images · En direct',
  'Frame generation · On launch': 'Génération d’images · Au lancement',
  'Upscaling · On launch': 'Mise à l’échelle · Au lancement',
  // Session exit confirmation (paused game before desktop / update restart).
  'Switch to desktop?': 'Passer au Bureau ?',
  'Restart to finish update?': 'Redémarrer pour terminer la mise à jour ?',
  'is paused and will be closed before switching to the desktop. Unsaved progress will be lost.':
      'est en pause et va être fermé avant de passer au Bureau. La progression non sauvegardée sera perdue.',
  'is paused and will be closed before restarting. Unsaved progress will be lost.':
      'est en pause et va être fermé avant le redémarrage. La progression non sauvegardée sera perdue.',
  'Close game and switch': 'Fermer le jeu et basculer',
  'Close game and restart': 'Fermer le jeu et redémarrer',
  // Diagnostics, log viewer, system health & rescue actions.
  'Diagnostics & rescue': 'Diagnostics et dépannage',
  'Logs': 'Journal',
  'System health': 'État du système',
  'Checking system…': 'Vérification du système…',
  'Inspecting active services and hardware backends.':
      'Vérification des services actifs et des backends matériels.',
  'Health check failed': 'Échec de la vérification',
  'System health checks are not available on this platform.':
      'Les vérifications système ne sont pas disponibles sur cette plateforme.',
  'InputPlumber': 'InputPlumber',
  'Compositor': 'Compositeur',
  'NetworkManager': 'NetworkManager',
  'UPower': 'UPower',
  'umu-run': 'umu-run',
  'MAKO': 'MAKO',
  'Memory cgroup': 'Cgroup mémoire',
  'Storage': 'Stockage',
  'OK': 'OK',
  'Warning': 'Avertissement',
  'Error': 'Erreur',
  'Active': 'Actif',
  'Inactive': 'Inactif',
  'Not detected': 'Non détecté',
  'Level': 'Niveau',
  'Domain': 'Domaine',
  'Debug': 'Débogage',
  'Info': 'Info',
  'Loading logs…': 'Chargement du journal…',
  'Reading recent launcher activity.':
      'Lecture de l’activité récente du launcher.',
  'Could not read logs': 'Impossible de lire le journal',
  'No log entries': 'Aucune entrée dans le journal',
  'Launcher logs will appear here once written.':
      'Les journaux du launcher apparaîtront ici dès leur écriture.',
  'No matching log entries': 'Aucune entrée correspondante',
  'Change the level or domain filter to see more entries.':
      'Changez le filtre de niveau ou de domaine pour voir plus d’entrées.',
  'Reset controller': 'Réinitialiser la manette',
  'Force stop Steam': 'Forcer l’arrêt de Steam',
  'Export config backup': 'Sauvegarder la configuration',
  'Controller reset': 'Manette réinitialisée',
  'Could not reset controller': 'Impossible de réinitialiser la manette',
  'Steam stopped': 'Steam arrêté',
  'Steam was not running': 'Steam n’était pas lancé',
  'Could not stop Steam': 'Impossible d’arrêter Steam',
  'Could not export backup': 'Impossible d’exporter la sauvegarde',
  'Rescue actions are not available on this platform':
      'Les actions de secours ne sont pas disponibles sur cette plateforme',
  'Controller reset is not available':
      'La réinitialisation de la manette n’est pas disponible',
  // Legion Go fixes & localized errors.
  'Maps the gyroscope to mouse or right stick; stays active while this mode is selected':
      'Associe le gyroscope à la souris ou au stick droit ; reste actif tant que ce mode est sélectionné',
  'Toolkit UI scale (QT/GDK, 100–250 %) applied at launch; does not change Gamescope render resolution':
      'Échelle d’interface toolkit (QT/GDK, 100–250 %) appliquée au lancement ; ne change pas la résolution de rendu gamescope',
  'File not found': 'Fichier introuvable',
  'Permission denied': 'Accès refusé',
  'Could not read file': 'Impossible de lire le fichier',
  'Compositor unavailable; launching apps is disabled':
      'Compositeur indisponible ; le lancement d’applications est désactivé',
  'Secondary Xwayland unavailable; some Steam games may not appear':
      'Second Xwayland indisponible ; certains jeux Steam peuvent ne pas s’afficher',
  // Activity statistics & multi-volume storage.
  'Activity statistics': 'Statistiques d’activité',
  'Launch games to track play time and recent sessions.':
      'Lancez des jeux pour suivre votre temps de jeu et vos sessions récentes.',
  'Total play time': 'Temps de jeu total',
  'Games played': 'Jeux joués',
  'Most played': 'Les plus joués',
  'Recently launched': 'Récemment lancés',
  'External storage': 'Stockage externe',
  'Internal': 'Interne',
  'Modules & capabilities': 'Modules et capacités',
  'Storage volumes': 'Volumes de stockage',
  'SD card': 'Carte SD',
  'USB drive': 'Clé USB',
  // Bazzite UI iso-mockup quick menu headings & statuses.
  'Screen & audio': 'Écran et audio',
  'Cut': 'Coupé',
  'Graphics engines': 'Moteurs graphiques',
  'Live telemetry': 'Télémétrie en direct',
  // Settings hub subtitles & sections.
  'Unified Global and Per-game screen · same view as Game profile':
      'Écran unifié Global et Par jeu · même vue que Profil du jeu',
  'Automatic sources (Steam, Flatpak, emulation) and scanned game folders':
      'Sources automatiques (Steam, Flatpak, émulation) et dossiers de jeux scannés',
  'Visual list of applications, artwork and individual launch settings':
      'Liste visuelle des applications, jaquettes et réglages de lancement individuels',
  'Wi-Fi networks, band selection, access point pinning (BSSID), WireGuard and Bluetooth':
      'Réseaux Wi-Fi, choix de bande, verrouillage de borne (BSSID), WireGuard et Bluetooth',
  'Language, updates, service health, hardware info and troubleshooting':
      'Langue, mises à jour, santé des services, informations matérielles et dépannage',
  'Display, smart dock, charge limit, AC/Battery profile and Auto Eco mode':
      'Écran, dock intelligent, limite de charge, profil Secteur/Batterie et mode Éco auto',
  'Controllers, InputPlumber, Guide button, vibration and joystick LED rings':
      'Manettes, InputPlumber, bouton Guide, vibrations et anneaux LED joysticks',
  'System accent colour': 'Couleur d’accent du système',
  'Applies uniformly to active tiles, segments, sliders, icons and LED rings.':
      'S’applique de manière uniforme aux tuiles actives, segments, jauges, icônes et anneaux LED.',
  'Night light': 'Mode nuit',
  'Reduces blue light in the evening': 'Réduit la lumière bleue en soirée',
  'User session': 'Session utilisateur',
  'Local playtime tracking': 'Suivi du temps de jeu local',
  'Records session duration for each application':
      'Enregistre la durée des sessions pour chaque application',
  'Output and built-in speakers': 'Sortie et haut-parleurs intégrés',
  'Output device': 'Périphérique de sortie',
  'Master volume': 'Volume principal',
  'Input and interface effects': 'Entrée et effets d’interface',
  'Mute microphone': 'Couper le microphone',
  'Synced with the quick menu': 'Synchronisé avec le menu rapide',
  'Status bar and shortcuts': 'Barre d’état et raccourcis',
  'Could not switch the audio output': 'Impossible de changer la sortie audio',
  'System & device': 'Système & appareil',
  'Play statistics': 'Statistiques d’activité',
  'Readability and behaviour': 'Lisibilité et comportement',
  'Interface animations': 'Animations de l’interface',
  'Smooth transitions of the drawers and the controller focus':
      'Transitions fluides des tiroirs et du focus manette',
  'Complete quick menu by default': 'Menu rapide complet par défaut',
  'Shows every expert setting (GPU, CPU, SMT) as soon as it opens':
      'Affiche tous les réglages experts (GPU, CPU, SMT) dès l’ouverture',
  'Shows the bar of the sources, changed with L and R':
      'Affiche la barre des sources, à changer avec L et R',
  'Shows the left / right level in the top bar':
      'Affiche le niveau gauche / droite dans la barre haute',
  'Show the network': 'Afficher le réseau',
  'Launcher sound effects': 'Effets sonores du launcher',
  'Discreet sounds when moving with the controller':
      'Retours sonores discrets au déplacement à la manette',
  'Changes apply live to the home screen and the quick menu':
      'Modifications appliquées en direct sur l’accueil et le menu rapide',
  'Clock in the status bar': 'Horloge dans la barre d’état',
  'Show date': 'Afficher la date',
  'Show console battery': 'Afficher la batterie console',
  'Show controller battery': 'Afficher la batterie des manettes',
  'Desktop mode button in the dock': 'Bouton Mode Bureau dans le dock',
  'Adds quick access to the desktop session':
      'Ajoute un accès rapide vers la session Bureau',
  'Airplane mode is turned on. Turn it off to show Wi-Fi networks.':
      'Le mode avion est activé. Désactivez-le pour afficher les réseaux Wi-Fi.',
  'No Wi-Fi adapter detected or NetworkManager inactive.':
      'Aucun adaptateur Wi-Fi détecté ou NetworkManager inactif.',
  'Wi-Fi is turned off. Turn it on above to list networks in range.':
      'Le Wi-Fi est désactivé. Activez-le ci-dessus pour lister les réseaux à portée.',
  'No Wi-Fi networks in range.': 'Aucun réseau Wi-Fi à portée.',
  'WireGuard VPN': 'VPN WireGuard',
  'Import a .conf': 'Importer un .conf',
  'From local storage': 'Depuis le stockage local',
  'Import from phone': 'Importer via téléphone',
  'Local transfer via QR code': 'Transfert local par QR code',
  'Airplane mode is turned on. Turn it off to use Bluetooth.':
      'Le mode avion est activé. Désactivez-le pour utiliser le Bluetooth.',
  'Turn on Bluetooth above to manage your controllers and headsets.':
      'Activez le Bluetooth ci-dessus pour gérer vos manettes et casques.',
  'No saved Bluetooth devices.': 'Aucun périphérique Bluetooth enregistré.',
  'Fixed': 'Fixe',
  'Pinned AP': 'Borne figée',
  'Auto AP': 'Borne auto',
  'Details & AP': 'Détails & borne',
  'Login required': 'Identifiant requis',
  'In range': 'À portée',
  'Auto roaming': 'Roaming auto',
  // Settings row tiles & Library pages.
  'Portrait': 'Portrait',
  'Wide': 'Large',
  'Media': 'Média',
  'Apps': 'Apps',
  'Configured applications': 'Applications configurées',
  'No application in this category': 'Aucune application dans cette catégorie',
  'Local application': 'Application locale',
  // Library and Applications pages.
  'No automatic source': 'Aucune source auto',
  'Add an installed application': 'Ajouter une application installée',
  'Games installed with Steam': 'Jeux installés avec Steam',
  'Launch and synchronisation': 'Exécution et synchronisation',
  'Not needed: Windows starts them itself':
      'Inutile : Windows les démarre lui-même',
  'Refresh the catalogue': 'Actualiser le catalogue',
  'Scanning the sources…': 'Analyse des sources en cours…',
  'microSD card': 'Carte microSD',
  'All of them': 'Toutes',
  'Filter': 'Filtre',
  'Back on the home screen': 'De nouveau à l’accueil',
  'Back to home': 'Retour à l’accueil',
  'Close the app': 'Fermer l’app',
  'Pause menu': 'Menu pause',
  'Yes': 'Oui',
  'No, stays on screen': 'Non, reste affichée',
  'No, keeps playing': 'Non, continue',
  'Presentation': 'Présentation',
  'Pin as a favourite on the home screen': 'Épingler en favori sur l’accueil',
  'Shows the application in the favourites row':
      'Affiche l’application dans l’onglet Favoris',
  'Hide from the home screen': 'Masquer de l’accueil',
  'Keeps the application here, without its tile':
      'Garde l’application ici, sans sa tuile',
  'Launch in full screen': 'Lancer en plein écran',
  'Launch and session': 'Lancement et session',
  'Guide button action': 'Action du bouton Guide',
  'What a short press does during the session':
      'Comportement lors d’un appui court pendant la session',
  'Pause in the background': 'Mettre en pause en arrière-plan',
  'Hidden from the home screen': 'Masquée de l’accueil',
  'Only when the Guide button opens the pause menu':
      'Seulement quand le bouton Guide ouvre le menu pause',
  'Suspends the process under the Guide menu and on the home':
      'Suspend le processus pendant le menu Guide et à l’accueil',
  'Profile and management': 'Profil et gestion',
  'TDP, frame rate limit, OptiScaler, MAKO and controller for this title':
      'TDP, limite d’IPS, OptiScaler, MAKO et manette dédiés à ce titre',
  'Remove from the list of applications':
      'Retirer de la liste des applications',
  'Removes the tile without uninstalling the program':
      'Supprime la tuile du launcher sans désinstaller le programme',
  'Applications installed on the system':
      'Applications installées sur le système',
  'Added': 'Ajoutée',
  'Pick an executable, an AppImage or a .desktop file':
      'Sélectionner un exécutable, un AppImage ou un fichier .desktop',
  // Library hub.
  'Last scan': 'Dernier scan',
  'At startup': 'Au démarrage',
  'Steam library': 'Bibliothèque Steam',
  'Applications and launchers installed via Flatpak':
      'Applications et lanceurs installés via Flatpak',
  'Emulation & ROMs': 'Émulation & ROMs',
  'Configured emulators and system folders':
      'Émulateurs et dossiers systèmes configurés',
  'Desktop entries (.desktop)': 'Entrées bureau (.desktop)',
  'Disabled by default · includes Linux system tools':
      'Désactivé par défaut · inclut les outils système Linux',
  'Local game folders': 'Dossiers de jeux locaux',
  'No local folder configured. Add a directory containing your PC games or ROMs.':
      'Aucun dossier local configuré. Ajoutez un répertoire contenant vos jeux PC ou ROMs.',
  'Internal storage': 'Stockage interne',
  'Add a game folder…': 'Ajouter un dossier de jeux…',
  'Automatically scans Linux executables, AppImages and .exe files':
      'Scanne automatiquement les exécutables Linux, AppImage et .exe',
  'Windows executable runner (.exe)': 'Lanceur d’exécutables Windows (.exe)',
  'Used to launch Windows games from local folders':
      'Utilisé pour lancer les jeux Windows des dossiers locaux',
  'Close Steam after exiting a game': 'Fermer Steam après la sortie du jeu',
  'Frees RAM as soon as a Steam title closes':
      'Libère la RAM dès qu’un titre Steam est quitté',
  'Re-indexes Steam, Flatpak, emulation and local folders':
      'Réindexe Steam, Flatpak, l’émulation et vos dossiers locaux',
  'Performance & game profiles': 'Perfs & profils jeux',
  'By default': 'Par défaut',
  // Controllers hub.
  'Rings off': 'Anneaux éteints',
  'White rings': 'Anneaux blancs',
  'Synced to accent': 'Synchronisés à l’accent',
  'Detected devices': 'Périphériques détectés',
  'Default virtual controller (InputPlumber)':
      'Manette virtuelle par défaut (InputPlumber)',
  'DualSense (Gyro + touchpad)': 'DualSense (Gyro + pavé)',
  'DualSense mode exposes the native gyroscope and right touchpad to supported games.':
      'Le mode DualSense expose le gyroscope natif et le pavé tactile droit aux jeux compatibles.',
  'Launcher Guide button': 'Bouton Guide du launcher',
  'Short press to open the in-game overlay':
      'Appui court pour ouvrir l’overlay en jeu',
  'Right touchpad': 'Pavé tactile droit',
  'Moves the cursor in menus and desktop windows · synced with the quick menu':
      'Déplace le curseur dans les menus et fenêtres bureau · synchronisé avec le menu rapide',
  'Vibration intensity': 'Intensité des vibrations',
  'Strong': 'Fort',
  'Joystick LEDs (RGB rings)': 'LEDs des joysticks (anneaux RGB)',
  'Accent color': 'Couleur d’accent',
  // Online cover search (Steam Store + SteamGridDB).
  'Search cover online': 'Chercher une jaquette en ligne',
  'Edit search': 'Modifier la recherche',
  'Apply': 'Appliquer',
  'Searching…': 'Recherche en cours…',
  'Downloading cover…': 'Téléchargement de la jaquette…',
  'No cover found': 'Aucune jaquette trouvée',
  'Could not search covers online': 'Impossible de chercher les jaquettes',
  'Press X to try another search': 'Appuyer sur X pour modifier la recherche',
  'Could not download the cover': 'Impossible de télécharger la jaquette',
  'Could not save the cover': 'Impossible d’enregistrer la jaquette',
  'Cover updated': 'Jaquette mise à jour',
  'SteamGridDB API key': 'Clé API SteamGridDB',
  'Optional · unlocks SteamGridDB alongside Steam Store cover search':
      'Optionnelle · active SteamGridDB en plus du Steam Store',
  'Configured': 'Configurée',
  'SteamGridDB API key saved': 'Clé API SteamGridDB enregistrée',
  'SteamGridDB API key cleared': 'Clé API SteamGridDB effacée',
  'Title, Steam ID or sgdb:ID': 'Titre, ID Steam ou sgdb:ID',
  'Developer': 'Développeur',
  'Release': 'Sortie',
  'Genres': 'Genres',
  'Provider ID': 'ID fournisseur (Steam / SGDB)',
  'No game info found': 'Aucune information trouvée pour ce jeu',
  'Game info updated': 'Informations du jeu mises à jour',
  'Could not fetch game info': 'Impossible de récupérer les infos du jeu',
  'Cover reset': 'Jaquette réinitialisée',
  'Game info': 'Infos du jeu',
  'Search game online': 'Chercher le jeu en ligne',
  'Search online (Steam / SteamGridDB) or choose a local image':
      'Chercher en ligne (Steam / SteamGridDB) ou choisir une image locale',
  'Custom cover active · search online, replace or reset':
      'Jaquette personnalisée · chercher en ligne, remplacer ou réinitialiser',
  'Search online (Steam / SteamGridDB) by title or ID':
      'Chercher en ligne (Steam / SteamGridDB) par titre ou ID',
  'Target a game (title or ID)': 'Cibler un jeu (titre ou ID)',
  'Choose a local image…': 'Choisir une image locale…',
  'Reset custom cover': 'Réinitialiser la jaquette',
  'Sync library': 'Tout synchroniser',
  'Syncing…': 'Synchro…',
  'Library synced': 'Bibliothèque synchronisée',
  'Library already up to date': 'Bibliothèque déjà à jour',
  'Nothing to sync': 'Rien à synchroniser',
  'Artwork': 'Images',
  'Cover': 'Jaquette',
  'Background image': 'Image de fond',
  'Search background online': 'Rechercher un fond en ligne',
  'Downloading background…': 'Téléchargement de l’image de fond…',
  'Could not search backgrounds online':
      'Impossible de rechercher les images de fond en ligne',
  'No background found': 'Aucune image de fond trouvée',
  'Could not download the background':
      'Impossible de télécharger l’image de fond',
  'Could not save the background': 'Impossible d’enregistrer l’image de fond',
  'Background updated': 'Image de fond mise à jour',
  'Background removed': 'Image de fond retirée',
  'Game ID': 'Identifiant du jeu',
  'Launch': 'Lancer',
  'Start the application now (even if hidden from home)':
      'Démarrer l’application maintenant (même masquée de l’accueil)',
  'Keyboard navigation': 'Navigation clavier',
  'Maps D-pad and left stick to arrow keys, A to Enter and B to Escape':
      'D-pad et stick gauche → flèches, A → Entrée, B → Échap',
  'Could not apply keyboard navigation':
      'Impossible d’appliquer la navigation clavier',
};
