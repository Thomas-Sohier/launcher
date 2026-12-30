part of 'strings.dart';

const _frHardware = <String, String>{
  // Power & display hub.
  'Built-in display and dock': 'Écran intégré et dock',
  'Native refresh rate': 'Fréquence d’écran native',
  'Turns off the internal display and routes audio to HDMI when an external display is detected':
      'Éteint l’écran interne et bascule l’audio sur HDMI dès qu’un écran externe est détecté',
  'Idle on the home screen · the console stays awake':
      'Inactivité sur l’accueil · la console reste allumée',
  'Automatic sleep': 'Mise en veille automatique',
  'On battery after the screen turns off':
      'Sur batterie après extinction de l’écran',
  'Limit charge to 80 %': 'Limiter la charge à 80 %',
  'Preserves battery health while the console stays plugged in or docked':
      'Préserve la batterie lorsque la console reste branchée ou sur dock',
  'Low battery warning (console)': 'Alerte batterie faible (console)',
  'Low battery warning (TrueStrike controllers)':
      'Alerte batterie faible (manettes TrueStrike)',
  'Monitors the left and right controllers separately':
      'Surveille séparément les contrôleurs gauche et droit',
  'Automatic AC / Battery switching': 'Bascule automatique Secteur / Batterie',
  'Adjusts TDP and refresh rate to the power source; on battery, the lower of this and the game profile applies':
      'TDP et écran suivent l’alimentation ; sur batterie, le plus bas avec le profil du jeu l’emporte',
  'TDP on AC': 'TDP sur secteur',
  'Refresh rate on AC': 'Fréquence sur secteur',
  'TDP on battery': 'TDP sur batterie',
  'Refresh rate on battery': 'Fréquence sur batterie',
  'Automatic Eco mode': 'Mode Éco automatique',
  'Enable Eco mode below a battery threshold':
      'Activer le mode Éco sous un seuil de batterie',
  'Automatically caps power and frame rate to finish your session':
      'Plafonne automatiquement la puissance et les IPS pour finir sa session',
  'Battery life': 'Autonomie',
  'What matters most': 'Ce qui compte le plus',
  'Longest battery life': 'Autonomie max',
  'Light': 'Léger',
  'Maximum': 'Maximum',
  'Unchanged': 'Inchangée',
  'Panel backlight saving': 'Économie de rétroéclairage',
  'On battery · lowers the backlight, colours shift a little':
      'Sur batterie · baisse le rétroéclairage, les couleurs changent un peu',
  'Panel saving is held by the desktop: restart the console':
      'Rétroéclairage pris par le Bureau : redémarrez la console',
  'Could not change the panel saving':
      'Impossible de changer l’économie de rétroéclairage',
  'Brightness in Eco mode': 'Luminosité en mode Éco',
  'Sets at once everything that decides how long the battery lasts: power, screen, sleep, eco mode and joystick LEDs.':
      'Règle d’un coup tout ce qui décide de l’autonomie : puissance, écran, veille, mode Éco et LED des joysticks.',
  'Longest battery life: 8 W and 60 Hz, then 6 W and 30 FPS once in eco mode. Made for 2D and older games; a heavy game will slow down.':
      'Autonomie max : 8 W et 60 Hz, puis 6 W et 30 FPS en mode Éco. Pour les jeux 2D et les jeux anciens ; un jeu lourd ralentira.',
  'Balanced: 10 W and 60 Hz, then 8 W and 30 FPS. Performance: 20 W and 144 Hz, the battery empties much faster.':
      'Équilibré : 10 W et 60 Hz, puis 8 W et 30 FPS. Performance : 20 W et 144 Hz, la batterie se vide bien plus vite.',
  'On mains power nothing changes. Each value can still be changed below; the choice then reads Custom.':
      'Sur secteur, rien ne change. Chaque valeur reste réglable plus bas ; le choix affiche alors Personnalisé.',
  'How many times per second the screen draws itself. 60 Hz draws less power than 144 Hz.':
      'Nombre de fois par seconde où l’écran se redessine. 60 Hz consomme moins que 144 Hz.',
  '144 Hz only helps in games that go past 60 frames per second.':
      '144 Hz ne sert qu’aux jeux qui dépassent 60 images par seconde.',
  'With a TV or a monitor plugged in, the built-in screen goes dark and the sound goes to HDMI. Both come back when it is unplugged.':
      'Quand un téléviseur ou un moniteur est branché, l’écran intégré s’éteint et le son passe en HDMI. Tout revient quand on le débranche.',
  'The screen is one of the largest draws of the console. It goes dark after this long without a key, on the home screen or with a paused game behind the Guide menu.':
      'L’écran est l’un des plus gros consommateurs de la console. Il s’éteint après ce délai sans appui, sur l’accueil ou avec un jeu en pause derrière le menu Guide.',
  'It never goes dark while you play. Any key lights it again.':
      'Il ne s’éteint jamais pendant que vous jouez. N’importe quelle touche le rallume.',
  'Once the screen is dark, the console goes to sleep after this long, on battery only. A sleeping console draws very little; an idle one empties its battery in a few hours.':
      'Une fois l’écran éteint, la console se met en veille après ce délai, sur batterie seulement. En veille elle consomme très peu ; allumée sans rien faire, elle vide sa batterie en quelques heures.',
  'Your game stays where it was. The delay starts again if you unplug the console meanwhile.':
      'Votre jeu reste où il en était. Le délai repart si vous débranchez la console entre-temps.',
  'The screen lowers its backlight and brightens the picture to make up for it, on battery only.':
      'L’écran baisse son rétroéclairage et éclaircit l’image pour compenser, sur batterie seulement.',
  'The stronger the level, the more it saves and the less faithful the colours are. Light is hard to notice; try Strong for text and 2D games.':
      'Plus le niveau est fort, plus il économise et moins les couleurs sont fidèles. Léger se remarque à peine ; essayez Fort pour le texte et les jeux 2D.',
  'A battery ages faster when it stays full. The limit suits a console that is mostly plugged in or docked.':
      'Une batterie vieillit plus vite quand elle reste pleine. La limite convient à une console le plus souvent branchée ou sur son dock.',
  'Turn it off before a day away: it gives back a fifth of the battery.':
      'Désactivez-la avant une journée dehors : vous retrouvez un cinquième de la batterie.',
  'Uses one power limit and screen rate when plugged in, another on battery, and switches as soon as you plug or unplug.':
      'Utilise une limite de puissance et une fréquence d’écran sur secteur, d’autres sur batterie, et bascule dès qu’on branche ou débranche.',
  'On battery, the lower of this limit and the game’s own profile applies. A value you change while playing wins in that game, until you plug or unplug.':
      'Sur batterie, le plus bas entre cette limite et le profil du jeu s’applique. Une valeur changée en jouant l’emporte dans ce jeu, jusqu’à ce qu’on branche ou débranche.',
  'Plugged in, power costs no battery life: only heat and fan noise limit it.':
      'Branchée, la puissance ne coûte pas d’autonomie : seuls la chaleur et le bruit du ventilateur la limitent.',
  'The setting that matters most for battery life: it bounds what the processor and the graphics chip may draw.':
      'Le réglage qui compte le plus pour l’autonomie : il borne ce que le processeur et la puce graphique peuvent consommer.',
  '6 to 8 W: 2D and older games. 10 to 12 W: most games at 30 or 40 FPS. 15 W and more: heavy, recent games.':
      '6 à 8 W : jeux 2D et anciens. 10 à 12 W : la plupart des jeux à 30 ou 40 FPS. 15 W et plus : jeux récents et lourds.',
  'The screen and the rest of the console add a few watts. The estimate comes from what was measured in your games.':
      'L’écran et le reste de la console ajoutent quelques watts. L’estimation vient de ce qui a été mesuré dans vos jeux.',
  '60 Hz draws less than 144 Hz and shows 30 and 60 FPS evenly.':
      '60 Hz consomme moins que 144 Hz et affiche 30 et 60 FPS sans à-coups.',
  'A 48 or 72 FPS limit needs 144 Hz, which costs battery life: prefer 30, 40 or 60 FPS on battery.':
      'Une limite à 48 ou 72 FPS demande 144 Hz, ce qui coûte de l’autonomie : préférez 30, 40 ou 60 FPS sur batterie.',
  'Below the threshold, the console limits power and frame rate, lowers the screen and turns off the CPU boost, to keep what is left for your game.':
      'Sous le seuil, la console limite la puissance et les images par seconde, baisse l’écran et coupe le boost du processeur, pour garder ce qui reste à votre jeu.',
  'Everything goes back to its place once you plug in. A value you change while playing wins in that game.':
      'Tout revient en place dès qu’on branche. Une valeur changée en jouant l’emporte dans ce jeu.',
  'The battery level at which eco mode starts. The earlier it starts, the more you gain: at 30 %, almost a third of the battery is used sparingly.':
      'Le niveau de batterie où le mode Éco démarre. Plus il démarre tôt, plus on y gagne : à 30 %, près d’un tiers de la batterie s’use au ralenti.',
  'The most the processor and the graphics chip may draw once in eco mode. A game already set lower keeps its own limit.':
      'Le maximum que le processeur et la puce graphique peuvent consommer en mode Éco. Un jeu déjà réglé plus bas garde sa limite.',
  '30 FPS asks for about half the work of 60 FPS. It is the limit that saves the most in a game that would otherwise run fast.':
      '30 FPS demande environ deux fois moins de travail que 60 FPS. C’est la limite qui économise le plus dans un jeu qui tournerait vite sans elle.',
  'The screen comes down to this brightness when eco mode starts, never up. Your own level comes back when you plug in.':
      'L’écran descend à cette luminosité quand le mode Éco démarre, il ne monte jamais. Votre niveau revient quand vous branchez.',
  'Raise it by hand at any time: eco mode leaves it alone after that.':
      'Remontez-la à la main quand vous voulez : le mode Éco n’y touche plus ensuite.',
  'The rings around the joysticks draw power as long as they are lit, in games too. Turned off, they cost nothing.':
      'Les anneaux autour des joysticks consomment tant qu’ils sont allumés, en jeu aussi. Éteints, ils ne coûtent rien.',
  'Trigger threshold': 'Seuil de déclenchement',
  'TDP cap in Eco mode': 'Plafond TDP en mode Éco',
  'Frame rate limit in Eco mode': 'Limite d’images en mode Éco',
  'Open performance & game profiles': 'Ouvrir Perfs & profils jeux',
  'Manual TDP settings, GPU clock, OptiScaler, MAKO and per-game profiles':
      'Réglages TDP manuels, horloge GPU, OptiScaler, MAKO et profils par titre',
  // System hub.
  'Launcher settings reset': 'Paramètres du launcher réinitialisés',
  'Interface language': 'Langue de l’interface',
  'Restart Wi-Fi driver': 'Redémarrer le pilote Wi-Fi',
  'Reset controller (InputPlumber)': 'Réinitialiser la manette (InputPlumber)',
  'Reconnects virtual controllers and restores profiles':
      'Reconnecte les contrôleurs virtuels et restaure les profils',
  'Terminates a stuck Steam client in the background':
      'Termine un client Steam bloqué en arrière-plan',
  'Export configuration backup': 'Exporter une sauvegarde de la configuration',
  'View system logs': 'Consulter les journaux système',
  'Confirm settings reset?': 'Confirmer la réinitialisation des paramètres ?',
  'Reset launcher settings': 'Réinitialiser les paramètres du launcher',
  // Wi-Fi network page.
  'Gaming stability and radio band': 'Stabilité en jeu et bande radio',
  'Forcing a band avoids drops when the access point automatically switches between 2.4 GHz, 5 GHz and 6 GHz.':
      'Forcer une bande évite les coupures lorsque la borne bascule automatiquement entre 2,4 GHz, 5 GHz et 6 GHz.',
  'Stay on this access point (pin BSSID)':
      'Rester sur cette borne (figer le BSSID)',
  'Pinned access point · no roaming to other access points':
      'Borne figée · aucune recherche d’autre borne',
  'May automatically switch to another access point':
      'Peut basculer automatiquement vers un autre point d’accès',
  'Hide access point pinning explanation':
      'Masquer l’explication sur le verrouillage de borne',
  'Why pin the access point?': 'Pourquoi figer la borne Wi-Fi ?',
  'A network often has several access points (one per band or repeater). While gaming or streaming with Moonlight, searching for a better access point causes stutters — and can even hang some Wi-Fi chips (MT7922) until a reboot.':
      'Un réseau possède souvent plusieurs bornes (une par bande ou par répéteur). En jeu ou en streaming Moonlight, la recherche d’une meilleure borne provoque des saccades — et peut même bloquer certaines puces Wi-Fi (MT7922) jusqu’au redémarrage.',
  'Turn this option off if you move to another room or change routers.':
      'Désactivez cette option si vous changez de pièce ou de routeur.',
  'Link information': 'Informations de liaison',
  'Access point (BSSID)': 'Borne (BSSID)',
  'Pinned': 'Figée',
  'Auto-connect': 'Connexion automatique',
  'Automatically reconnects whenever this network is in range':
      'Se reconnecte automatiquement dès que ce réseau est à portée',
  'Reassociate on selected band': 'Réassocier sur la bande choisie',
  'Forces a new radio association on the selected band':
      'Force une nouvelle association radio sur la bande sélectionnée',
  'Forget this network': 'Oublier ce réseau',
  'Deletes the password, preferred band and pinned access point':
      'Supprime le mot de passe, la bande préférée et la borne figée',
  'Active frequency': 'Fréquence active',
  'Networks nearby': 'Réseaux Wi-Fi',
  'Bluetooth peripherals': 'Périphériques Bluetooth',
  'Full lists': 'Listes complètes',
  'Every network in range, saved or not':
      'Tous les réseaux à portée, enregistrés ou non',
  'Search, pair and forget a device':
      'Rechercher, appairer et oublier un appareil',
  'WireGuard tunnels': 'Tunnels WireGuard',
  'Add or remove a tunnel': 'Ajouter ou retirer un tunnel',
  'Wi-Fi is turned off': 'Le Wi-Fi est désactivé',
  'Tunnel turned off': 'Tunnel désactivé',
  'This network is joined by itself': 'Ce réseau est rejoint automatiquement',
  'This network is no longer joined by itself':
      'Ce réseau n’est plus rejoint automatiquement',
  'Hide': 'Masquer',
  'Show': 'Afficher',
  // Settings > System.
  'General and updates': 'Général et mises à jour',
  'Search for updates': 'Vérifier les mises à jour',
  'Machine details': 'Informations système',
  'Launcher version': 'Version du launcher',
  'Services': 'Santé du système',
  'Reloads the Wi-Fi card if no network responds':
      'Recharge la carte Wi-Fi si aucun réseau ne répond plus',
  'Copies settings, per-game profiles and history to the backup folder of the launcher':
      'Copie réglages, profils par jeu et historique dans le dossier de sauvegarde du launcher',
  'Shows the latest events of the launcher':
      'Affiche les derniers événements du launcher',
  'Interface, home and sounds go back to their defaults':
      'Interface, accueil et sons reviennent à leurs valeurs par défaut',
  'Yes, reset': 'Oui, réinitialiser',
  'Appearance, home, status bar, sounds and quick menu go back to their defaults. Your games, folders, favourites, profile and language are kept.':
      'Apparence, accueil, barre d’état, sons et menu rapide reviennent à leurs valeurs par défaut. Vos jeux, dossiers, favoris, profil et langue sont conservés.',
  // GameConfigView.
  'Power mode': 'Mode d’énergie',
  'Manual GPU clock': 'Horloge GPU manuelle',
  'Image filter': 'Filtre d’image',
  'FSR sharpness': 'Netteté FSR',
  'Stats (MangoHud)': 'Stats (MangoHud)',
  'Unlimited': 'Illimité',
  'Sharp': 'Net',
  'Integer': 'Entier',
  'Screen': 'Écran',
  'Paddle': 'Palette',
  'Controller': 'Manette',
  'Restore': 'Rétablir',
  'Modified for this game': 'Modifié pour ce jeu',
  'Inherited from global profile': 'Hérité du profil global',
  'Power and pacing': 'Alimentation et cadence',
  'CPU and GPU': 'Processeur et GPU',
  'Locks the GPU clock to avoid fluctuations':
      'Verrouille la fréquence GPU pour éviter les variations',
  'Active pipeline': 'Chaîne active',
  'OptiScaler (on launch)': 'OptiScaler (au lancement)',
  'Resolution ratio': 'Ratio de résolution',
  'MAKO (frame generation)': 'MAKO (génération d’images)',
  'Enable MAKO': 'Activer MAKO',
  'Frame generation controlled live from the quick menu':
      'Génération d’images pilotable en direct depuis le menu rapide',
  'Multiplier': 'Multiplicateur',
  'Type exposed to the game': 'Type exposé au jeu',
  'Activation': 'Activation',
  'Sensitivity': 'Sensibilité',
  'Back paddles (Legion Go / Deck)': 'Palettes arrière (Legion Go / Deck)',
  'Reset all to global profile': 'Tout réinitialiser au profil global',
  'Global (default)': 'Global (défaut)',
  'Full-screen view': 'Vue plein écran',
  'Left paddle (L4)': 'Palette gauche (L4)',
  'Left paddle (L5)': 'Palette gauche (L5)',
  'Right paddle (R4)': 'Palette droite (R4)',
  'Right paddle (R5)': 'Palette droite (R5)',
  'Stats hidden': 'Masquées',
  'Unpin': 'Désépingler',
  'Turn MAKO on first': 'Activez d’abord MAKO',
  'Depends on an option that is off': 'Dépend d’une option désactivée',
  'Set by the mode': 'Géré par le mode',
  'Follows the global profile': 'Suit déjà le profil global',
  'CPU turbo boost': 'CPU Boost',
  'Display refresh': 'Rafraîchissement',
  'Upscaling engine': 'Upscaler',
  'Screen refresh': 'Rafraîchissement écran',
  'SMT (multithreading)': 'SMT (multithreading)',
  'Full stats': 'Complet',
  'Gamescope and display': 'Gamescope et affichage',
  'Scaling and presentation': 'Mise à l’échelle et présentation',
  'Reset overrides': 'Réinitialisation',
  'R stick': 'Stick D',
  'L2 aim': 'Visée L2',
  'L1 aim': 'Visée L1',
  'Frame limit': 'Limite d’images',
  'Optimise this game': 'Optimiser ce jeu',
  'Finds the lowest power that keeps the pace':
      'Cherche la puissance la plus basse qui tient la cadence',
  'A: stop': 'A : arrêter',
  'The power of this machine cannot be set':
      'La puissance de cette machine ne se règle pas',
  'This session gives no frame rate':
      'Cette session ne donne pas les images par seconde',
  'Looks for the lowest power limit that keeps the game at its frame limit, two watts at a time.':
      'Cherche la limite de puissance la plus basse qui garde le jeu à sa limite d’images, de deux watts en deux watts.',
  'Choose the frame limit first, press A, close the menu and play a demanding scene for a few minutes. Opening a menu starts the current step again.':
      'Choisissez d’abord la limite d’images, appuyez sur A, fermez le menu et jouez quelques minutes une scène exigeante. Ouvrir un menu recommence l’étape en cours.',
  'Press A again to stop: the former settings come back.':
      'Appuyez de nouveau sur A pour arrêter : les réglages d’avant reviennent.',
  'The result is saved in the profile of the game. In a heavier scene, one or two more watts may be needed.':
      'Le résultat est enregistré dans le profil du jeu. Dans une scène plus lourde, un ou deux watts de plus peuvent être nécessaires.',
  'Optimisation stopped, former settings restored':
      'Optimisation arrêtée, réglages d’avant rétablis',
  'Optimisation started: close the menu and play a demanding scene':
      'Optimisation lancée : fermez le menu et jouez une scène exigeante',
  'Optimisation impossible: the power cannot be set':
      'Optimisation impossible : la puissance ne se règle pas',
  'Optimisation stopped: no frame rate was measured':
      'Optimisation arrêtée : aucune cadence mesurée',
  'Optimisation stopped: the power was changed meanwhile':
      'Optimisation arrêtée : la puissance a été changée entre-temps',
  'Render resolution': 'Résolution de rendu',
  'Only for Steam games': 'Seulement pour les jeux Steam',
  'Fewer pixels, fewer watts: best with the FSR image filter. Steam games, at the next start':
      'Moins de pixels, moins de watts : à associer au filtre d’image FSR. Jeux Steam, au prochain lancement',
  'The size a Steam game draws in; gamescope enlarges the picture to the screen.':
      'La taille dans laquelle un jeu Steam dessine ; gamescope agrandit l’image à l’écran.',
  'Fewer pixels ask less of the graphics processor: the same frame rate holds with fewer watts.':
      'Moins de pixels demandent moins au processeur graphique : la même cadence tient avec moins de watts.',
  'Choose FSR as image filter to keep the picture sharp. The game may also need the new size in its own settings.':
      'Choisissez FSR comme filtre d’image pour garder une image nette. Le jeu peut aussi demander la nouvelle taille dans ses propres réglages.',
  'Applies the next time the game starts. Games started without Steam keep the size of the screen.':
      'S’applique au prochain lancement du jeu. Les jeux lancés sans Steam gardent la taille de l’écran.',
  'To last longer': 'Pour tenir plus longtemps',
  'No frame limit: 30 or 60 FPS would let the console rest.':
      'Aucune limite d’images : 30 ou 60 IPS laisseraient souffler la console.',
  'MangoHud stats': 'Stats MangoHud',
  'Turning it off saves battery in light games':
      'Désactiver économise la batterie sur les jeux légers',
  'Worth turning off for some emulators':
      'Utile à désactiver sur certains émulateurs',
  'DualSense enables native gyro and touchpad in compatible games.':
      'DualSense active le gyroscope natif et le pavé tactile sur les jeux compatibles.',
  'Not available on this machine': 'Non disponible sur cette machine',
  'Not available in this session': 'Non disponible dans cette session',
  'Not available: gyro always on in this mode':
      'Non disponible : gyroscope toujours actif dans ce mode',
  'Not available with this controller driver':
      'Non disponible avec ce pilote de manette',
  'Global setting: change it in the global profile':
      'Réglage global : à changer dans le profil global',
  'Fixed by the global profile': 'Fixée par le profil global',
  'Not available for Steam games': 'Non disponible pour les jeux Steam',
  'Global default value': 'Valeur par défaut globale',
  'Pin': 'Épingler',
  'Pinned to the quick menu': 'Épinglé au menu rapide',
  'Applied to all games': 'Appliqué à tous les jeux',
  'No active override — this game follows the global profile entirely.':
      'Aucune surcharge active — ce jeu suit entièrement le profil global.',
  'Restore all': 'Tout rétablir',
  'Game configuration (Global)': 'Configuration des jeux (Global)',
  'Global profile': 'Profil global',
  'Set in the game in native mode': 'Se règle dans le jeu en mode natif',
  'Hints the CPU frequency governor (amd_pstate_epp)':
      'Indique au CPU s’il doit privilégier la vitesse ou l’économie',
  'Choose the profile': 'Choisir le profil',
  // Quick menu.
  'Reading…': 'Lecture…',
  'Not available': 'Non disponible',
  'Not available without gamescope': 'Non disponible sans gamescope',
  'Not available on this screen': 'Non disponible sur cet écran',
  'Not available: MangoHud is not running':
      'Non disponible : MangoHud n’est pas lancé',
  'Only one output detected': 'Une seule sortie détectée',
  'Turned off by airplane mode': 'Désactivé par le mode avion',
  'No tunnel connected': 'Aucun tunnel connecté',
  'No tunnel set up': 'Aucun tunnel configuré',
  'No game running': 'Aucun jeu lancé',
  'The current rate cannot be read': 'Fréquence actuelle illisible',
  'The rates of this screen are not known': 'Fréquences de cet écran inconnues',
  'Half-rate shading': 'Ombrage demi-taux',
  'GPU frequency': 'Fréquence GPU',
  'More settings': 'Plus de réglages',
  'NIS sharpness': 'Netteté NIS',
  'Comfort and sensors': 'Confort et capteurs',
  'Pinned options': 'Options épinglées',
  'Gamescope filter and stats': 'Filtre Gamescope et stats',
  'Advanced (CPU & GPU)': 'Avancé (CPU & GPU)',
  'Screen, audio, connections and sensors':
      'Écran, audio, connexions et capteurs',
  'OptiScaler / MAKO chain, scaling and stats':
      'Chaîne OptiScaler / MAKO, mise à l’échelle et stats',
  'Default profile applied to all games':
      'Profil par défaut appliqué à tous les jeux',
  'Custom profile': 'Profil personnalisé',
  'Same as default': 'Identique au défaut',
  'Quality ratio': 'Ratio qualité',
  // Controllers, power and display.
  'Virtual profile and input': 'Profil virtuel et saisie',
  'Open the controller manager': 'Ouvrir le gestionnaire de manettes',
  'Connected controllers, Bluetooth pairing and batteries':
      'Manettes connectées, appairage Bluetooth et batteries',
  'No vibration': 'Off',
  'Moderate': 'Moyen',
  'Rings unlit': 'Éteintes',
  'Warning off': 'Désactivée',
  'AC': 'Secteur',
  'Built-in controller': 'Intégré',
  'Left controller': 'Manette gauche',
  'Right controller': 'Manette droite',
  'Pair': 'Associer',
  'Look for devices': 'Rechercher',
  'Bluetooth is off. Turn it on to pair new controllers or headsets.':
      'Le Bluetooth est désactivé. Activez-le pour associer de nouvelles manettes ou casques audio.',
  'No device yet. Put one in pairing mode, then search.':
      'Aucun appareil. Mettez-en un en mode appairage, puis lancez la recherche.',
  'The console sensors (touchpad and gyroscope) are set from the quick menu.':
      'Les capteurs de la console (pavé tactile et gyroscope) se règlent directement depuis le Menu rapide.',
  'Controllers hub · InputPlumber & BlueZ':
      'Hub manettes · InputPlumber & BlueZ',
  'Sleep timer': 'Minuterie de veille',
  'Puts the console to sleep after a countdown':
      'Met la console en veille à la fin du compte à rebours',
  'Going to sleep in 1 minute': 'Mise en veille dans 1 minute',
  'Estimated battery': 'Autonomie estimée',
  // Hardware tuning & VRAM limits.
  'Cap TDP boost spikes': 'Plafonner les pics de TDP',
  'TDP boost cap': 'Plafond pics TDP',
  'Slow boost (sPPT)': 'Boost lent (sPPT)',
  'Slow PPT (sPPT)': 'PPT lent (sPPT)',
  'Fast boost (fPPT)': 'Boost rapide (fPPT)',
  'Fast PPT (fPPT)': 'PPT rapide (fPPT)',
  'Thermal limit': 'Limite thermique',
  'Auto-TDP min': 'Auto-TDP min',
  'Auto-TDP min power': 'Puissance min Auto-TDP',
  'Min GPU clock': 'Fréquence GPU min',
  'GPU min clock': 'Horloge GPU min',
  'Max CPU clock': 'Fréquence CPU max',
  'CPU max frequency': 'Fréquence CPU max',
  'VRAM limit': 'Limite VRAM',
  'Custom VRAM limit': 'Limite VRAM personnalisée',
  'Caps the VRAM budget reported to games at launch':
      'Plafonne la mémoire vidéo annoncée aux jeux au lancement',
  'Adjusts TDP dynamically to hold the FPS target':
      'Ajuste le TDP dynamiquement pour tenir la limite d’images',
  'Lowest power limit Auto-TDP can drop to':
      'Puissance minimale sous laquelle Auto-TDP ne descend pas',
  'Smooths power spikes (SPL+2 W / SPL+5 W)':
      'Lisse les pics de puissance (SPL+2 W / SPL+5 W)',
  'Target APU temperature ceiling': 'Température maximale visée pour l’APU',
  'Caps the maximum CPU clock frequency':
      'Plafonne la fréquence maximale du processeur',
  'Minimum GPU clock floor in manual mode':
      'Fréquence minimale du GPU en mode manuel',
  'Limits short-term slow and fast power boosts to SPL+2 W and SPL+5 W.':
      'Limite les boosts de puissance court terme à SPL+2 W et SPL+5 W.',
  'Reduces sudden fan ramps and heat spikes without lowering sustained TDP.':
      'Réduit les accélérations brusques du ventilateur et les pics de chaleur sans baisser le TDP soutenu.',
  'Maximum power the APU can sustain for a few minutes before settling at TDP.':
      'Puissance maximale que l’APU peut maintenir quelques minutes avant de revenir au TDP.',
  'Must stay at or above TDP and at or below fast boost.':
      'Doit rester supérieure ou égale au TDP et inférieure ou égale au boost rapide.',
  'Peak power the APU can draw for a few seconds during sudden load spikes.':
      'Puissance de pointe que l’APU peut consommer quelques secondes lors d’un pic de charge.',
  'Lowering it trims fan spikes and improves battery stability.':
      'La baisser réduit les pics du ventilateur et stabilise l’autonomie.',
  'Target APU temperature ceiling in °C.':
      'Température maximale visée pour l’APU en °C.',
  'Lowering it keeps the console cooler and quieter at the cost of earlier throttling.':
      'La baisser garde la console plus fraîche et silencieuse au prix d’une réduction plus tôt.',
  'Dynamically lowers or raises TDP during gameplay to hold your FPS limit.':
      'Baisse ou monte le TDP automatiquement en jeu pour tenir votre limite d’images.',
  'Set an FPS limit first so Auto-TDP has a target to track.':
      'Fixez d’abord une limite d’images pour donner un objectif à Auto-TDP.',
  'Lowest power limit in watts that Auto-TDP is allowed to drop to.':
      'Puissance minimale en watts sous laquelle Auto-TDP ne descend pas.',
  'Raise it if light scenes or menus feel sluggish.':
      'Montez-la si les scènes légères ou les menus semblent lents.',
  'Sets a minimum GPU clock floor in MHz while manual GPU clock is active.':
      'Fixe un plancher de fréquence GPU en MHz lorsque l’horloge GPU manuelle est active.',
  'Helps prevent sudden clock drops and stutter in lighter scenes.':
      'Évite les chutes brutales de fréquence et les saccades dans les scènes légères.',
  'Caps the maximum CPU frequency in MHz across online cores.':
      'Plafonne la fréquence maximale du CPU en MHz sur les cœurs actifs.',
  'Useful to save battery or leave more TDP headroom for the GPU.':
      'Utile pour économiser la batterie ou laisser plus de marge de TDP au GPU.',
  'Sets the VRAM budget reported to games at launch (DXVK and Mesa).':
      'Définit la mémoire vidéo annoncée aux jeux au lancement (DXVK et Mesa).',
  'Useful on AMD APUs in BIOS Auto mode when a game misreads available video memory.':
      'Utile sur les APU AMD en mode BIOS Auto lorsqu’un jeu lit mal la mémoire vidéo disponible.',
};
