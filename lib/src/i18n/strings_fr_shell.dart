part of 'strings.dart';

const _frShell = <String, String>{
  'Graphics': 'Graphismes',
  'Help': 'Aide',
  'Added to the quick menu': 'Ajouté au menu rapide',
  'Removed from the quick menu': 'Retiré du menu rapide',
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
  'MAKO — Advanced': 'MAKO — Avancé',
  'OptiScaler — Advanced': 'OptiScaler — Avancé',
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
  'Display & Graphics': 'Affichage & Graphismes',
  'Controller & Gyro': 'Manette & Gyro',
  'Summary': 'Résumé',
  'Gamescope FSR is active with OptiScaler. Set Image filter to Linear to avoid stacking two upscalers.':
      'Le FSR de Gamescope est actif avec OptiScaler. Réglez Filtre d’image sur Linéaire pour éviter de cumuler deux upscalers.',
  'MAKO and OptiScaler frame generation are both active. Disable one to avoid double frame generation.':
      'La génération d’images MAKO et celle d’OptiScaler sont toutes deux actives. Désactivez-en une pour éviter un doublon.',
  'Clears every override saved for this game':
      'Efface toutes les surcharges enregistrées pour ce jeu',
  'Overrides reset to global defaults':
      'Surcharges réinitialisées sur les réglages globaux',
  'Reset to global default': 'Réinitialisé sur le réglage global',
  'CPU affinity': 'Affinité CPU',
  'Physical cores assigned to the game process (no kernel hotplug)':
      'Cœurs physiques assignés au processus du jeu (sans hotplug noyau)',
  'All cores': 'Tous les cœurs',
  'core': 'cœur',
  'cores': 'cœurs',
  'Scaling mode': 'Mode de mise à l’échelle',
  'Used by FSR and NIS scaling filters':
      'Utilisé par les filtres de mise à l’échelle FSR et NIS',
  'Allow tearing': 'Autoriser le tearing',
  'Variable rate shading': 'Shading à taux variable',
  'Dynamic': 'Dynamique',
  'Flatpak applications': 'Applications Flatpak',
  'Square': 'Carré',
  'Custom': 'Personnalisé',
  'Blue': 'Bleu',
  'White': 'Blanc',
  'Cyan Bazzite': 'Cyan Bazzite',
  'Steam Blue': 'Bleu Steam',
  'Emerald': 'Émeraude',
  'Grid columns': 'Colonnes visibles',
  'Tiles across the home screen and the folder grids':
      'Tuiles par rangée à l’accueil et dans les dossiers',
  'Green': 'Vert',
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
  'Auto': 'Auto',
  'Adjusting switches to the custom mode': 'Le réglage passe en mode Perso',
  'The current mode cannot be read': 'Mode actuel illisible pour le moment',
  'The current display level cannot be read':
      'Niveau d’affichage illisible pour le moment',
  'Reset': 'Réinitialiser',
  'Airplane': 'Avion',
  'Touchpad': 'Pavé tactile',
  'Motion sensors': 'Capteurs de mouvement',
  'Keyboard': 'Clavier',
  'Mouse': 'Souris',
  'Wireless': 'Sans fil',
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
  'No apps configured': 'Aucune application configurée',
  'Change': 'Modifier',
  'Select': 'Sélectionner',
  'Back': 'Retour',
  'Close': 'Fermer',
  'Play': 'Lancer',
  'Open': 'Ouvrir',
  'Run': 'Lancer',
  'Power': 'Alimentation',
  'Power options': 'Options d’alimentation',
  'Restart': 'Redémarrer',
  'Power off': 'Éteindre',
  'Options': 'Options',
  'Favorites': 'Favoris',
  'Favorite': 'Favori',
  'All software': 'Tous les logiciels',
  'Last launched': 'Derniers lancés',
  'All': 'Tout',
  'Emulation': 'Émulation',
  'PC games': 'Jeux PC',
  'My additions': 'Mes ajouts',
  'Added to favourites': 'Ajoutée aux favoris',
  'Removed from favourites': 'Retirée des favoris',
  'Game profile (performance & graphics)': 'Profil du jeu (perfs & graphismes)',
  'Add to favourites': 'Ajouter aux favoris',
  'Remove from favourites': 'Retirer des favoris',
  'Technical details': 'Détails techniques',
  'Launch command': 'Commande de lancement',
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
  'Could not switch to the desktop': 'Impossible de passer au Bureau',
  'Pausable': 'Pausable',
  'Realtime session': 'Session temps réel',
  'Background': 'Arrière-plan',
  'Identifier': 'Identifiant',
  'Press a button or combo': 'Appuyez sur un bouton ou une combinaison',
  'The next gesture will become your Guide button.':
      'Le prochain geste deviendra votre bouton Guide.',
  'Cancel': 'Annuler',
  'Volume': 'Volume',
  'Muted': 'Sourdine',
  'Effect volume': 'Volume des effets',
  'Games': 'Jeux',
  'Game folders': 'Dossiers de jeux',
  'Scanning…': 'Analyse…',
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
  'Subtitle': 'Sous-titre',
  'Badge': 'Badge',
  'File': 'Fichier',
  'Arguments': 'Arguments',
  'Working folder': 'Dossier de travail',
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
  'Unclosed quote: nothing was saved':
      'Guillemet non fermé : rien n’a été enregistré',
  'Nothing after the backslash: nothing was saved':
      'Rien après la barre oblique inverse : rien n’a été enregistré',
  'No application added yet': 'Aucune application ajoutée',
  'Pick a program or a .desktop file: it gets its own tile on the home screen.':
      'Choisissez un programme ou un fichier .desktop : il aura sa tuile à l’accueil.',
  'Remove this application?': 'Retirer cette application ?',
  'Remove this folder?': 'Retirer ce dossier ?',
  'Yes, remove': 'Oui, retirer',
  'Add an application': 'Ajouter une application',
  'Choose a file…': 'Choisir un fichier…',
  'The applications installed on this machine appear here.':
      'Les applications installées sur cette machine apparaissent ici.',
  'Program': 'Programme',
  'Already added': 'Déjà ajoutée',
  'Already on the home screen': 'Déjà sur l’accueil',
  'Choose an application': 'Choisir une application',
  'No applications': 'Aucune application',
  'Edit': 'Modifier',
  'Image': 'Image',
  'No image': 'Sans image',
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
  'Virtual keyboard': 'Clavier virtuel',
  'Delete': 'Effacer',
  'Space': 'Espace',
  'Cursor': 'Curseur',
  'Symbols': 'Symboles',
  'Letters': 'Lettres',
  'Shift': 'Majuscules',
  'Cursor left': 'Curseur à gauche',
  'Cursor right': 'Curseur à droite',
  // Toasts.
  'Cannot read input device': 'Périphérique d’entrée illisible',
  'Input devices cannot be read: add your user to the “input” group, then log in again.':
      'Périphériques d’entrée illisibles : ajoutez votre utilisateur au groupe « input », puis reconnectez-vous.',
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
  'Guide set to': 'Bouton Guide',
  'Guide learned but could not be saved':
      'Bouton Guide appris mais non enregistré',
  'Could not save setting': 'Impossible d’enregistrer le réglage',
  'Could not save performance profiles':
      'Impossible d’enregistrer les profils de performance',
  'Could not save controller profiles':
      'Impossible d’enregistrer les profils manette',
  'Could not switch virtual controller':
      'Impossible de changer la manette virtuelle',
  'Could not apply back-paddle mappings':
      'Impossible d’appliquer les palettes arrière',
  'Could not apply gyro settings':
      'Impossible d’appliquer le réglage du gyroscope',
  'Limits how many logical CPU cores stay online':
      'Limite le nombre de cœurs logiques actifs',
  'Folder added': 'Dossier ajouté',
  'Folder removed': 'Dossier retiré',
  'Folder already added': 'Dossier déjà ajouté',
  'Could not open the folder': 'Impossible d’ouvrir le dossier',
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
  'Home filters': 'Filtres sur l’accueil',
  'Low battery warning': 'Alerte batterie faible',
  'Controller low battery warning': 'Alerte batterie faible manette',
  'Auto eco mode': 'Mode éco automatique',
  'Eco threshold': 'Seuil du mode éco',
  'Eco TDP': 'TDP en mode éco',
  'Eco FPS limit': 'Limite FPS en mode éco',
  'Eco mode off': 'Mode éco désactivé',
  'Battery eco': 'Éco batterie',
  'AC / Battery profile': 'Profil Secteur / Batterie',
  'Power draw': 'Consommation',
  'AC TDP': 'TDP secteur',
  'AC refresh rate': 'Rafraîchissement secteur',
  'Battery TDP': 'TDP batterie',
  'Battery refresh rate': 'Rafraîchissement batterie',
  'Virtual controller': 'Manette virtuelle',
  'Gyro mode': 'Mode gyroscope',
  'Maps the gyroscope to mouse or right stick in games without native support':
      'Associe le gyroscope à la souris ou au stick droit dans les jeux sans support natif',
  'Gyro activation': 'Activation gyroscope',
  'Gyro sensitivity': 'Sensibilité gyroscope',
  'Invert gyro Y axis': 'Inverser axe Y',
  'Always': 'Toujours',
  'Hold L2': 'Maintenir L2',
  'Hold L1': 'Maintenir L1',
  'Hold paddle': 'Maintenir palette',
  'LeftPaddle1': 'Palette gauche 1',
  'LeftPaddle2': 'Palette gauche 2',
  'RightPaddle1': 'Palette droite 1',
  'RightPaddle2': 'Palette droite 2',
  'RightPaddle3': 'Palette droite 3',
  'Smart dock mode': 'Mode Dock intelligent',
  'Controls': 'Réglages',
  'Tab': 'Onglet',
  'GPU': 'GPU',
  'VRAM': 'VRAM',
  'Power & Cooling': 'Alimentation et refroidissement',
  'Battery power': 'Puissance batterie',
  'Fan': 'Ventilateur',
  'Active game': 'Jeu actif',
  'Details': 'Détails',
  'Audio output': 'Sortie audio',
  'Speakers': 'Haut-parleurs',
  'Headphones': 'Casque',
  'USB audio': 'Audio USB',
  'Joystick LEDs': 'LEDs des joysticks',
  'Auto sleep': 'Veille automatique',
  'Screenshot saved': 'Capture enregistrée',
  'Could not take screenshot': 'Impossible de prendre une capture',
  'Screenshots are not supported here':
      'Les captures d’écran ne sont pas prises en charge ici',
  'Vibration': 'Vibration',
  'Power preference (EPP)': 'Préférence d’énergie (EPP)',
  'Default': 'Défaut',
  'Power saver': 'Économie',
  'Balanced power': 'Équilibré éco',
  'Balanced perf': 'Équilibré perf',
  'Hints the CPU frequency governor (amd_pstate_epp) how aggressively to boost clocks.':
      'Indique au régulateur CPU (amd_pstate_epp) avec quelle réactivité monter en fréquence.',
  'Power saver keeps clocks lower for better battery life; Performance favours responsiveness and higher clocks.':
      'Économie garde des fréquences plus basses pour la batterie ; Perf privilégie la réactivité et des fréquences plus élevées.',
};
