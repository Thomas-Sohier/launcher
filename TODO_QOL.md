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
- [ ] **Batterie des manettes ailleurs** : page *Manettes* (pastille par
  manette) et icône manette du pied de page (icône générique fixe). Associer
  une batterie à son `InputDeviceInfo` demandera de remonter du
  `power_supply` au nœud `event*` (même périphérique HID).

## Profil

- [ ] **Avatar** : initiale sur une couleur dérivée du nom ; nom modifiable
  seulement dans la config. Minimum : clé `avatar` (chemin d'image). Ensuite :
  catégorie *Profil* dans les Paramètres, avatars prédéfinis + « Image… » via le
  navigateur de dossiers de *Jeux*. Le nom à la manette demande un clavier
  virtuel (chantier séparé).

## Accueil

- [ ] **Retour visuel au lancement** : `ControllerSignal.launching` ne fait
  rien (`shell_controller.dart`) ; rien ne bouge pendant le démarrage (jusqu'à
  `launch_timeout_ms`). Indicateur sur la tuile ou voile « Lancement de X… ».
- [ ] **Icônes automatiques** : sans `icon`, une lettre sur dégradé. Chercher
  l'icône dans le thème freedesktop / le `Icon=` du `.desktop` correspondant à
  `exec` (Firefox, Kodi… en ont une).
- [ ] **Bande vide entre tuiles et dock** (1080p) : y afficher « Dernier
  lancement : il y a 2 h » (l'historique existe), voire un temps de jeu.
- [ ] **Veille d'écran** : atténuation après inactivité (burn-in sur TV).

## Paramètres

- [ ] **Valeurs en texte brut** : pastille de couleur pour l'accent,
  interrupteur pour On/Off, barre pour le volume, aperçu pour la forme des
  tuiles, chevrons `‹ valeur ›` pour signaler qu'une valeur se fait défiler.
- [ ] **Moonlight** : 20 lignes à plat, valeurs d'enum non traduites
  (`auto`, `normal`, `remote.name`). Intertitres (Hôte / Flux / Entrées /
  Avancé) et traductions.
- [x] **Taille de l'interface** : `ui_scale` (75–150 %) réglable dans
  *Paramètres › Apparence* et appliqué à tous les écrans.
- [ ] **Catégorie Affichage** : `overscan_safe_area_fraction` seulement en
  config ; écran de calibrage de l'overscan (repères aux coins).
- [ ] **Catégorie Réseau** (*port*) : interface, IP, SSID.
- [ ] **À propos** : seulement la version. Ajouter nom de machine, IP, OS /
  noyau, uptime, espace disque, résolution.
- [ ] **Fond d'écran** : couleur unie ou image en config seulement ; pas de
  choix dans l'interface, pas d'assombrissement ni de flou.
- [ ] **« Manettes connectées »** : ligne non sélectionnable, pourrait ouvrir
  la page *Manettes*.

## Overlay, menus, toasts

- [ ] **Rappels B/A de l'overlay** sur le dock (déjà dans `TODO.md`, voir
  `overlay_1920x1080.png`).
- [ ] **En-tête de l'overlay** : titre + « En pause » seulement. Vignette de
  l'appli, « En pause depuis 12 min ».
- [x] **Toasts** : taille fixe en pixels (minuscule en 4K) ; suivent
  désormais la hauteur de l'écran et la taille de l'interface.
- [ ] **Toasts** : pas d'icône, pas de distinction erreur / info.
- [ ] **Éteindre** : exécuté sans confirmation ni compte à rebours.
