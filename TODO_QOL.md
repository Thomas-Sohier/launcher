# TODO — QoL visuelle

Points relevés en passant en revue les goldens (`test/goldens/`) et le code
de l'accueil, de la barre d'état, des Paramètres, de l'overlay et des toasts :
ce qui fonctionne mais reste trop brut. Les points marqués *port* touchent au
système et passent par un contrat (`AGENTS.md`, § Portabilité).

## Barre d'état

- [x] **Icône réseau** (*port*) : `StatusBar` savait afficher filaire / hors
  ligne, mais `HomeContainer` ne lui passait jamais l'état (Wi-Fi « connecté »
  en permanence). Désormais `NetworkPort` → `LinuxNetwork` (route par défaut,
  `/sys/class/net`, `/proc/net/wireless`), relu toutes les 5 s : câble en
  filaire, Wi-Fi en 3 crans, hors ligne barré, rien si inconnu (repli
  `UnsupportedNetwork` hors Linux).
- [x] **Horloge** : `clock_format` (24 h / 12 h), `show_date` (date courte
  « jeu. 22 oct. », à gauche près de l'avatar) ; *Paramètres › Apparence ›
  Barre d'état* règle horloge, date, réseau et batteries.
- [x] **Batterie des manettes dans la barre d'état** (*port*) :
  `ControllerBatteryPort` → `LinuxControllerBattery`
  (`/sys/class/power_supply`, portée `Device`, filtre `BTN_GAMEPAD`), relu
  toutes les 15 s ; rouge sous 25 %, éclair en charge.
- [x] **Batterie des manettes ailleurs** : `ControllerBattery.inputNode`
  remonte du `power_supply` au nœud `event*` du périphérique HID ;
  `controllerBatteriesByDeviceProvider` rattache chaque batterie à son
  `InputDeviceInfo` (repli sur le nom). Page *Manettes* : pastille par
  manette (`ControllerBatteryBadge`), chiffre rouge sous 25 %, éclair en
  charge. Pied de page : la batterie la plus basse à côté de l'icône manette,
  masquée avec `show_controller_battery`.

## Profil

- [x] **Avatar** : l'initiale sur une couleur dérivée du nom reste le défaut ;
  la clé `avatar` accepte `#RRGGBB` (couleur prédéfinie) ou un chemin d'image
  (relatif à la config), et la catégorie *Paramètres › Profil* propose le nom
  (en lecture), le cycle *Automatique* → six couleurs → *Automatique*, et
  *Choisir une image…* qui rouvre le navigateur de dossiers de *Jeux* en mode
  image (images avant sous-dossiers, sans « Utiliser ce dossier »). Une image
  introuvable laisse l'initiale.
- [ ] **Nom à la manette** : `user_name` reste dans la configuration ; l'éditer
  à la manette demande un clavier virtuel (chantier séparé).

## Accueil

- [x] **Retour visuel au lancement** : `LaunchNotice` monte un voile sombre
  (`theme.launchScrim`) avec une carte « RetroArch / Démarrage… » et un
  indicateur circulaire accentué, affiché tant que la FSM est en
  `LifecycleState.starting` — soit pendant tout `launch_timeout_ms` au pire —
  puis retiré en fondu. `ControllerSignal.launching` reste le signal d'entrée
  côté shell, mais l'affichage suit l'état, donc il disparaît aussi quand le
  démarrage échoue (`failed` → toast d'erreur, retour à l'accueil).
- [ ] **Icônes automatiques** : sans `icon`, une lettre sur dégradé. Chercher
  l'icône dans le thème freedesktop / le `Icon=` du `.desktop` correspondant à
  `exec` (Firefox, Kodi… en ont une).
- [x] **Bande vide entre tuiles et dock** (1080p) : `LastLaunchLine`
  (`features/home/presentation/widgets/last_launch_line.dart`) y écrit
  « Dernier lancement : RetroArch · il y a 2 h » — titre de la tuile et
  `LaunchRecord.at`, avec `AppStrings.ago` (« à l’instant », `min`, `h`, `j`,
  puis la date). L'historique passe en version 2 (`{id, title, at}`) et reste
  lisible en version 1 (liste d'ids, sans date : la ligne n'affiche alors que
  le titre) ; `lastLaunchProvider` alimente la ligne, `launchOrderProvider`
  garde l'ordre des rangées. La ligne est dessinée seulement si la bande fait
  au moins trois lignes de texte (`HomeScreen.bandBuilder`), donc absente d'un
  720p à 150 %. Golden `home_last_launch_1920x1080.png`.
- [ ] **Temps de jeu** : l'historique horodate le début d'une session (`at`)
  mais pas sa durée ; afficher « 12 h de jeu » demande d'enregistrer aussi la
  fin (retour à l'accueil, fermeture) et de cumuler par application.
- [ ] **Veille d'écran** : atténuation après inactivité (burn-in sur TV).

## Paramètres

- [x] **Valeurs en texte brut** : chaque ligne dit ce qu'elle contient sans
  le nommer. `RowDef` porte la décoration (`toggle`, `swatch`, `level`,
  `preview`, `cycles`) : les réglages marche/arrêt affichent un interrupteur
  (pastille qui glisse, accent quand c'est actif), la couleur d'accentuation
  sa pastille, le volume une barre de niveau suivie du pourcentage, la forme
  des tuiles un rectangle au rapport choisi, et toute valeur qui défile
  d'une liste se cadre de chevrons `‹ valeur ›` (place réservée, chevrons
  allumés avec le focus, jamais de valeur qui saute).
- [x] **Moonlight** : quatre intertitres — *Hôte* / *Stream* / *Entrées* /
  *Avancé* — et des valeurs en mots : `Automatique` au lieu de `auto`,
  `Oui`/`Non` pour l'optimisation WAN, `H.264`/`H.265`/`AV1`, `x11-vdpau`,
  `Verbeux`/`Débogage`, `Non` pour le surround coupé. Les intertitres de
  section sont traduits (`_SectionHeading` passait le libellé brut).
- [x] **Taille de l'interface** : `ui_scale` (75–150 %) réglable dans
  *Paramètres › Apparence* et appliqué à tous les écrans.
- [ ] **Catégorie Affichage** : `overscan_safe_area_fraction` seulement en
  config ; écran de calibrage de l'overscan (repères aux coins).
- [ ] **Catégorie Réseau** (*port*) : interface, IP, SSID. L'adresse est là
  (`NetworkStatus.address`, lue dans `/proc/net/fib_trie` et priorisée sur le
  réseau de la passerelle) et s'affiche dans *À propos* ; il reste le SSID, la
  catégorie elle-même et le nom des interfaces.
- [x] **À propos** : version, machine, système (`PRETTY_NAME`), noyau, uptime,
  disque (`df -P -k`), affichage (pixels physiques de la fenêtre) et adresse IP,
  derrière `SystemInfoPort` → `LinuxSystemInfo` (repli `UnsupportedSystemInfo`,
  « Inconnu » pour ce que le backend ne sait pas). Golden
  `settings_about_1920x1080.png` ; ce qui reste à valider sur la cible est dans
  `TODO.md`.
- [ ] **Fond d'écran** : couleur unie ou image en config seulement ; pas de
  choix dans l'interface, pas d'assombrissement ni de flou.
- [x] **« Manettes connectées »** : la ligne devient sélectionnable et
  `A` ouvre la page *Manettes* (intention de routage : `SettingsInput`
  l'exécute, `SettingsActions` la documente sans effet de bord).

## Overlay, menus, toasts

- [x] **Rappels B/A de l'overlay** : sortis de sous le panneau et posés dans
  son pied, sous une ligne de séparation, donc plus de collision avec les
  pastilles du dock dans la composition de repli (voir `overlay_1920x1080.png`,
  et l'entrée correspondante de `TODO.md`).
- [x] **En-tête de l'overlay** : vignette de la jaquette (`OverlayMenu.artwork`,
  repli sur l'icône d'état si le fichier a disparu), titre, et
  « En pause depuis 12 min » — calculé depuis `pausedSince` (le montage du menu,
  ou l'instant épinglé par les captures) et remis à jour toutes les 30 s ;
  « Stream actif » reste sans compteur. `_status` passe par `AppStrings`, donc
  traduit (`Paused for`, `En pause depuis`).
- [x] **Toasts** : taille fixe en pixels (minuscule en 4K) ; suivent
  désormais la hauteur de l'écran et la taille de l'interface.
- [x] **Toasts** : `Toast` porte une `ToastSeverity` ; le liseré et le glyphe
  suivent la sévérité (accent + ⓘ pour une confirmation, rouge de danger +
  cercle barré pour un refus ou un échec). Tous les chemins d'erreur des
  Paramètres (`_fail`), du lancement, de la fermeture et du cycle de vie
  passent par `error`, les confirmations restent en `info`. La couche est
  sortie de `main.dart` dans `ToastLayer` / `ToastPill`
  (`shared/notifications/toast_layer.dart`), donc capturable en golden.
- [x] **Éteindre** : `Redémarrer` et `Éteindre` ouvrent une confirmation
  (`PowerConfirmState`, *Annuler* par défaut) au lieu de partir sur A ;
  `Veille` reste immédiate. Même langage que les autres modales, et rappels
  B/A dans le panneau.
