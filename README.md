# 🎮 switch_launcher

> Un **launcher d'applications** maison en Flutter pour Linux/Sway, réplica de
> l'écran d'accueil de la Nintendo Switch, piloté à la manette — avec un
> **menu Guide** qui isole les entrées avant d'afficher l'interface ; les
> applications locales pausables sont gelées (`SIGSTOP`).

Cible : PC x86-64, Debian 12 (Bookworm), sortie HDMI, session kiosk `kiosk`,
manette Xbox One (Bluetooth) + clavier. Ce n'est **pas** un frontend
d'émulation ni un media center : c'est un **hub d'applis génériques**.

📄 La spécification complète vit dans [`docs/SPEC.md`](docs/SPEC.md).

---

## ✨ Fonctionnalités

- **UI réplica Switch** : thème graphite « Noir basique », rangée de jaquettes
  carrées alignée à gauche (la suivante déborde du bord droit), nom de
  l'application sélectionnée en cyan au-dessus, cadre de focus cyan pulsé
  partagé par tous les écrans, dock de pastilles rondes avec libellé, barre du
  bas avec aides boutons (Ⓐ Démarrer, Ⓑ Retour, L/R), barre de statut (avatar
  et date à gauche ; batterie des manettes, horloge et réseau à droite — pas de
  batterie machine).
- **Retour au lancement** : **A** sur une tuile n'est pas silencieux. Un voile
  sombre porte le nom de l'application qui démarre (« RetroArch » /
  « Démarrage… ») dès l'appui, avant même que le processus existe (un jeu
  Steam attend le démarrage du client), et reste sous l'application tant que
  le joueur ne revient pas au launcher (Guide, menu rapide, fin ou échec) :
  une fenêtre retrouvée qui ne dessine pas encore ne découvre plus l'accueil.
  L'accueil est figé derrière, la tuile ne peut plus être pressée deux fois
  (`LifecycleSnapshot.launching`).
- **Profil** : l'avatar rond de la barre d'état montre l'initiale du joueur sur
  une couleur dérivée du nom, sur une des six couleurs prédéfinies
  (`avatar = "#RRGGBB"`) ou l'image de son choix (`avatar = "moi.png"`,
  *Paramètres › Profil › Choisir une image…*), choisie dans le navigateur de
  dossiers des jeux ; une image disparue laisse l'initiale, jamais une case
  d'erreur.
- **Lisibilité à distance** : police **Nunito** embarquée (instances statiques
  400 à 800 de la police variable, licence OFL dans `assets/fonts/`), jamais
  laissée à fontconfig ; textes en semi-gras et échelle typographique pensée
  pour un canapé. Tout l'écran (accueil, Paramètres, Manettes, overlay Guide,
  menus, toasts) se dimensionne d'après la hauteur de la sortie, quelle que
  soit sa densité, puis selon *Paramètres › Apparence › Taille de
  l'interface* (75 à 150 %, 100 % par défaut).
- **Notifications** : un message s'affiche en bas de l'écran, une seule fois à
  la fois, et disparaît seul au bout de 4 s. La forme dit ce qu'il est : pastille
  à liseré et glyphe d'information dans la couleur d'accentuation pour une
  confirmation (« Ajouté aux favoris »), liseré et glyphe d'erreur dans le rouge
  de danger pour un refus ou un échec (« Réglage non enregistré : … »). Aucune
  action n'échoue en silence : un échec de lancement, de sauvegarde ou de scan
  s'annonce là.
- **Barre d'état** : l'icône réseau suit l'état réel, relu dès que le noyau
  signale un changement (câble, interface, route par défaut) :
  câble (`<··>`) en filaire, Wi-Fi en trois crans selon la qualité du lien,
  Wi-Fi barré ou câble marqué d'une croix hors ligne (pas de route par défaut),
  rien quand la plateforme ne sait pas le dire. La batterie de chaque manette
  sans fil (relue à sa connexion, à sa déconnexion et à chaque charge
  signalée par le pilote) s'affiche à gauche de l'horloge : rouge
  sous 25 %, éclair en charge. Horloge 24 h ou 12 h, date courte en option
  (« jeu. 22 oct. ») à côté de l'avatar. Tout se règle dans *Paramètres › Apparence › Barre
  d'état*. La batterie de la machine (laptop, console portable) s'affiche à droite du réseau (icône de niveau, éclair en charge, rouge sous 15 %, pourcentage) ; masquée sans batterie ou si UPower est absent. Lecture derrière trois ports, `BatteryPort` (UPower via D-Bus, événements `PropertiesChanged`, sans polling), `NetworkPort` et
  `ControllerBatteryPort` : `/proc/net/route`, `/sys/class/net`,
  `/proc/net/wireless` et `/proc/net/fib_trie` (adresse locale, reprise par
  *À propos*) pour le réseau, `/sys/class/power_supply` (xpadneo,
  hid-playstation, hid-nintendo…) pour les manettes sous Linux, relus sur
  les notifications netlink du noyau (routes et interfaces, uevents
  `power_supply`) lues sur un isolate qui dort tant que rien ne bouge. La
  batterie est rattachée à sa manette par le nœud d'entrée que le pilote
  expose (`event*`) : la page *Manettes* affiche donc un pourcentage par
  manette, et le pied de page de l'accueil rappelle celle qui est la plus
  basse à côté de l'icône manette. Seuls le
  signal Wi-Fi et un pourcentage affiché sont aussi relus toutes les 30 s, que
  le noyau ne notifie pas (ou pas toujours) ; sans netlink, repli sur un
  sondage toutes les 5 s (réseau) et 15 s (manettes). Repli sans icône hors
  Linux.
- **Sons de navigation** : tic de curseur, butée, validation, retour,
  lancement, ouverture/fermeture du menu Guide et changement de section,
  synthétisés au démarrage (aucun fichier audio) et joués sur un isolate dédié
  par le port `SoundOutputPort` : ALSA sur Linux, muets (raison journalisée)
  ailleurs. Désactivables dans *Paramètres › Apparence*.
- **100 % responsive** : aucune dimension en dur. Le même layout tient du petit
  moniteur à la TV 4K (16:9 / 16:10 / ultrawide), avec marge d'overscan TV.
- **Navigation manette-first** : tout est atteignable sans souris ni clavier.
- **Menu Guide contextuel** : une appli locale pausable affiche *Reprendre /
  Retour à l’accueil / Quitter / Paramètres / Alimentation*.
- **Bouton Bureau** (Bazzite) : une pastille *Bureau* entre *Paramètres* et
  *Alimentation* quitte la session de jeu pour le bureau (KDE) via
  steamos-manager (`SessionManagement1.SwitchToDesktopMode`, D-Bus session).
  Elle n'apparaît que si steamos-manager expose cette interface ; réglage
  `show_desktop_button` (*Paramètres › Apparence › Dock*). Contrat
  `DesktopModePort` (`features/desktop_mode/`), repli `UnsupportedDesktopMode`.
  Le retour se fait par l'entrée *Switch Launcher* du menu et du bureau de KDE
  (`deploy/bazzite/switch-launcher.desktop`, `steamosctl
  switch-to-game-mode`, marquée `OnlyShowIn=KDE` pour ne pas devenir une
  tuile du launcher), ou par *Return to Gaming Mode*.
- **Menu Power** : la pastille *Alimentation* du dock ou la ligne *Alimentation*
  du menu Guide ouvrent le même menu modal *Veille / Redémarrer / Éteindre*
  (B annule). *Veille* s'exécute sur A ; *Redémarrer* et *Éteindre* ouvrent
  d'abord une confirmation (*Annuler* sélectionnée par défaut, donc un double
  appui ne coupe rien) : la machine tombe avec le launcher, il n'y a pas de
  retour en arrière possible. Les actions passent par le port `PowerPort` :
  `systemctl` sur Linux (logind/polkit), `shutdown.exe`/`powrprof` sur Windows,
  `pmset`/`osascript` sur macOS, repli explicite ailleurs ; jamais par un shell,
  et un refus système est remonté en toast localisé.
- **Dossiers** : *Organisation en dossiers* (`folder_sources`, aussi réglable dans Paramètres › Apparence › Écran
  d'accueil : aucune source ou toutes) regroupe les applis par source, avec les
  noms du filtre de la Bibliothèque : *Steam*, *Émulation*, *Jeux PC* (jeux des
  dossiers de jeux), *Applications* (Flatpak et `.desktop`), *Mes ajouts*
  (entrées de `config.toml` et ajouts de Paramètres › Applications). La tuile dossier montre un
  aperçu 2×2 : au plus trois artworks, la quatrième cellule affichant le nombre
  d’applications. **A** ouvre le dossier : la rangée devient une **grille** de
  trois rangées de tuiles plus petites, sans dock (la grille prend sa place ; le
  curseur monte/descend de rangée en rangée sans pouvoir atteindre le dock, la
  grille défile par rangées quand le dossier est grand). Le nombre de colonnes
  vient de la largeur utile et les tuiles s'étirent pour la remplir. Le pied de
  page affiche le chemin (`Accueil › Jeux PC`). **B** revient à la racine, et
  le dock avec.
- **Dossiers de jeux** : *Paramètres › Jeux › Dossiers de jeux* ouvre un
  panneau piloté à la manette : la liste des dossiers choisis (**A** sur l'un
  d'eux le retire) et *Ajouter un dossier…*, un navigateur qui part du dossier
  personnel, des disques montés (`/media/<user>`, `/run/media/<user>`, `/mnt`)
  et de `/`, puis *Utiliser ce dossier*. Les sous-dossiers sont parcourus
  (6 niveaux, sans suivre les liens, dossiers cachés, de runtimes et de
  bibliothèques — `_CommonRedist`, `DirectX`, `jre`, `lib64`, `support`… —
  ignorés) et chaque jeu devient une tuile. Ce qu'est un jeu dépend de la
  plateforme :
  - **Linux** : un fichier **exécutable (+x)** dont l'en-tête est **ELF**
    (binaire natif, `Jeu.x86_64` Unity/Godot, `.AppImage`) ou un **script
    `#!`** (`start.sh` des jeux GOG), sans extension ou en `.x86_64`, `.x86`,
    `.AppImage`, `.sh`, `.bin` — les `.so` et fichiers de données ne sont même
    pas ouverts, et un fichier +x sans en-tête de programme (clé exFAT/NTFS) est
    ignoré. Lancé directement, depuis son dossier. Les `.exe` ne sont listés
    que si `exe_runner` est défini (`wine`, `umu-run`…) : `[exe_runner, <exe>]`.
  - **Windows** : un `.exe`, lancé directement.
  - **macOS** : un bundle **`.app`**, compté comme un seul jeu sans entrer
    dedans, lancé par `open -W -n`.

  Partout, installeurs, désinstalleurs, redistribuables, rapporteurs de crash
  et anti-triche sont écartés. La tuile porte le nom du sous-dossier du jeu
  (`Jeux/Hollow Knight/…` → *Hollow Knight*), ou celui de l'exécutable quand
  le dossier en contient plusieurs. **Jaquette** : une image posée dans le
  dossier du jeu ou à côté de l'exécutable — `cover`, `poster`, `boxart`,
  `folder`, le nom du jeu (`Hollow Knight.png`) ou `icon`, en
  `.png`/`.jpg`/`.webp` — sinon l'icône livrée avec le jeu (`support/icon.png`
  GOG, `UnityPlayer.png` Unity sous Linux, `.icns` du bundle sous macOS),
  copiée dans `~/.cache/switch-launcher/games/artwork/`. Sans image, la tuile
  garde son placeholder. Les jeux forment une rangée *Jeux* (ou
  entrent dans le dossier *Jeux PC* avec l'organisation en dossiers), et se
  masquent ou s'épinglent comme les autres tuiles. Le tout passe par le port
  `GameLibraryPort`, avec un repli qui explique pourquoi rien n'est trouvé
  ailleurs.
- **Applications ajoutées à la main** : *Paramètres › Applications › Applications
  ajoutées* liste les entrées de `config.toml` et *Ajouter une application…*
  ouvre le même navigateur en mode fichier : sont listés les exécutables (+x,
  ELF ou script), `.sh`, `.AppImage`, `.desktop` et, si `exe_runner` est réglé,
  les `.exe`. Le navigateur ne propose que deux points de départ : le dossier
  personnel et `/` (**Y** affiche les dossiers cachés, par exemple
  `~/.local/share/flatpak/exports/share/applications`). La tuile apparaît sans
  redémarrage (filtre *Mes ajouts*). Le titre est le `Name=` d'un `.desktop`,
  sinon le nom du fichier sans extension ; l'image est celle de son `Icon=`
  (chemin absolu, thème hicolor PNG/JPEG/WebP le plus grand, ou `pixmaps`,
  exports Flatpak compris), retrouvée à l'ajout et écrite dans `icon`.
  **A** sur une application ouvre son **éditeur** (enregistré aussitôt) :
  *Commande* (choisir un autre fichier ; l'id, l'image et les options sont
  gardés), *Image* (navigateur d'images, **Y** la retire), *Bouton Guide*
  (`profile` : met en pause, laisse tourner, arrière-plan ; ←/→ ou **A**),
  *Plein écran* et *Retirer cette application* (le fichier n'est pas touché).
  Pas de saisie de texte : le titre et les arguments se modifient dans
  `config.toml` (clavier virtuel au `TODO.md`).
- **Applications installées** (Linux) : trois sources lues **hors ligne**
  (seules les jaquettes Switch sont téléchargées, une fois),
  chacune activable dans *Paramètres › Jeux › Applications installées* et
  regroupable en dossier (`folder_sources`) : *Steam*, *Émulation*, *Applications*.
  - **Steam** (`steam:<appid>`) : `~/.local/share/Steam` (`libraryfolders.vdf`
    puis un `appmanifest_<appid>.acf` par jeu complètement installé) ;
    Proton, *Steam Linux Runtime*, *Steamworks Common Redistributables* et
    autres outils sont écartés. Jaquettes du cache local
    `appcache/librarycache/` (deux dispositions : `<id>/library_600x900.jpg`
    éventuellement dans un sous-dossier de hachage, ou
    `<id>_library_600x900.jpg` ; en-tête à défaut), jamais le réseau. **Steam
    n'est jamais lancé au démarrage** : un jeu démarre par
    `steam -silent steam://rungameid/<appid>` (argv fixe), ce qui ne lance le
    client que si besoin. Le client n'est pas suivi : le launcher attend
    (jusqu'à 3 min, mise à jour de Steam comprise, écran « Démarrage… ») le
    `reaper SteamLaunch AppId=<id>` du jeu et suit **son arbre de processus**,
    pas le groupe de Steam (le reaper ne crée pas de groupe) : pause, fermeture
    et fin de partie ne touchent jamais au client. Si un client Steam tourne
    sur un autre affichage (celui de KDE, launcher lancé depuis le Bureau),
    le lancement est refusé avec un message : le jeu s'ouvrirait hors du
    gamescope du launcher. La fenêtre du jeu a ensuite
    3 min pour apparaître (shaders Proton). `close_steam_after_game` (défaut `true`) est lu et
    réglable mais **pas encore appliqué** (voir `TODO.md`).
  - **Flatpak** (`flatpak:<appid>`) : les `.desktop` exportés par Flatpak
    (`/var/lib/flatpak/exports/share/applications`,
    `~/.local/share/flatpak/exports/share/applications`), lancés par
    `flatpak run <appid>`. Le client Steam Flatpak est écarté.
  - **Entrées `.desktop`** (`desktop:<fichier>`) : `~/.local/share/applications`
    puis `$XDG_DATA_DIRS/*/applications`, en respectant `NoDisplay`, `Hidden`,
    `Terminal`, `OnlyShowIn`/`NotShowIn` ; `Exec` découpé comme la spec
    freedesktop (guillemets, codes `%f %u %F %U %i %c %k` supprimés), jamais
    par un shell. Pas de doublon : les exports Flatpak, les `flatpak run …` et
    tout ce qui touche à Steam (`steam`, `steam://…`) ne sont pas listés ici.
  - **Émulation** (`emulation:<système>:<fichier>`) : ROMs d'EmuDeck dans
    `~/Emulation/roms/<dossier>`, un système par donnée (`EmulatedSystem`).
    Préréglage actuel : *Nintendo Switch* (`switch/`, `.nsp` `.xci` `.nca`
    `.nro`, titre sans blocs `[…]`/`(…)`), lancé par le premier émulateur
    trouvé : `~/Applications/publish/Ryujinx.sh`, `Ryujinx` dans le `PATH`,
    Flatpak `org.ryujinx.Ryujinx` (`<émulateur> <rom>`, jamais le script
    EmuDeck qui fait un `git pull`). Aucun émulateur : pas de tuile.
    **Jaquette Switch** : icône carrée de l'eShop téléchargée depuis
    `https://tinfoil.media/ti/<title id>/512/512` (identifiant `[01…]` du nom
    de fichier, ramené au jeu de base ; sans clé d'API), une seule fois, puis
    lue dans `~/.local/share/switch-launcher/covers/switch/`. Hors ligne ou
    sans identifiant : placeholder.
  Icône : chemin absolu ou thème hicolor (plus grande taille PNG/JPEG), puis
  `pixmaps` ; sans icône trouvée, placeholder. Contrat `AppSourcePort`
  (plutôt qu'une extension de `GameLibraryPort`, qui parle de dossiers à
  parcourir), repli `UnsupportedAppSource`.
- **Options de tuile (X)** : menu modal *Informations / Retirer de la liste /
  Fermer le logiciel*. Les informations (source, type, profil, commande,
  identifiant) sont en lecture seule ; retirer une tuile écrit son id dans
  `hidden_entries` sans toucher à l'entrée de configuration ; *Fermer le
  logiciel* n'apparaît que pour l'application en cours, session conservée
  comprise.
- **Ordre des tuiles — dernier lancement** : chaque rangée (sections, enfants
  des dossiers, favoris) place en tête les applications lancées le plus
  récemment ; un dossier prend la place de son enfant le plus récent, et les
  applications jamais lancées suivent dans l'ordre de la config. Un lancement
  compte quand la fenêtre de l'appli est apparue (`running`) : un échec ne
  bouge rien, une reprise après pause non plus. Au retour à l'accueil, l'appli
  lancée est la première tuile, sous le curseur. L'historique est un fichier
  d'état, `$XDG_STATE_HOME/switch-launcher/history.json`
  (`~/.local/state/…` par défaut, 200 ids au plus), pas une clé de
  `config.toml` ; le supprimer revient à l'ordre de la config une fois.
  Pour le garder, *Paramètres › Apparence › Écran d'accueil › Ordre des
  tuiles* passe de *Dernier lancement* à *Configuration* (`home_order =
  "config"`) : rangées, dossiers et favoris (dans l'ordre d'épinglage) ne
  bougent plus. L'historique continue d'être tenu, revenir à *Dernier
  lancement* ne perd rien ; la grille *Tous les logiciels* suit toujours le
  dernier lancement.
- **Dernier lancement sous la rangée** : la bande vide entre les tuiles et le
  dock (1920×1080, ultrawide) porte « Dernier lancement : RetroArch · il y a
  2 h » — titre de la tuile et date du dernier démarrage, pris dans
  l'historique, la date seule au-delà d'une semaine. Rien quand rien n'a encore
  été lancé, ni sur un écran qui n'a pas la place (petit écran à 150 %).
- **Tous les logiciels** : une rangée plus longue que la limite (12 tuiles par
  défaut, de 6 à 100 : *Paramètres › Apparence › Écran d'accueil › Tuiles par
  rangée*, `home_row_limit`) est coupée à cette limite et se termine par la tuile *Tous les logiciels* (glyphe grille + nombre), qui
  ouvre en grille toutes les applications du catalogue — toutes sections et
  sources confondues, hors tuiles retirées. Elle est
  classée par dernier lancement, comme les rangées. Dans la grille, **L/R**
  changent le filtre au lieu de la section : *Tout* (au départ), *Jeux* (Steam,
  émulation et jeux PC), *Steam*, *Émulation*, *Jeux PC* (dossiers de jeux),
  *Applications* (Flatpak et lanceurs du bureau) ou *Mes ajouts* (entrées de
  `config.toml`, dont celles ajoutées dans Paramètres › Applications). Les filtres vides sont sautés ; le cycle boucle. Le pied de
  page affiche le filtre en cours et son nombre (« ‹ Steam · 7 › ») ; le
  filtre n'est pas gardé : il revient à *Tout* à chaque ouverture de la grille.
  Le nombre de la tuile reste le total. La rangée *Favoris* n'est jamais
  coupée.
- **Favoris (Y)** : **Y** sur une tuile l'épingle (ou la détache) des favoris.
  Les tuiles épinglées forment une rangée *Favoris* en tête de la liste, par
  dernier lancement puis dans l'ordre où elles ont été épinglées, et portent
  une étoile sur la vignette.
  L'état vit dans `favorite_entries` ; la tuile reste aussi dans sa section
  d'origine. Un dossier n'est pas épinglable.
- **Session conservée** : Retour à l’accueil ne ferme pas l’application. Elle
  prend la tête de la rangée racine de chaque section, sous le curseur, avec
  une pastille *En pause* ; si
  elle figure déjà dans la rangée, elle y est déplacée, pas dupliquée.
  L’accueil reste navigable (tuiles, dossiers, sections, dock, favoris). **A**
  sur la session la reprend ; **A** sur une autre application ouvre *Fermer le
  logiciel ?* (*Annuler* par défaut, *Fermer et démarrer*) : une seule
  application tourne à la fois. Quand la session part (reprise, fermeture), le
  curseur reste sur la même tuile.
- **Cycle de vie robuste** : machine à états, groupes de processus, association
  fenêtre↔PID via le contrat `CompositorPort` (implémenté par Sway), timeouts de lancement/fermeture, récupération
  après crash du launcher (aucune appli ne reste gelée).
- **Input evdev indépendant du focus** : le Guide est capté même quand une
  appli plein écran a le focus. L'ouverture du menu attend une isolation
  exclusive acquittée (`EVIOCGRAB`), un état neutre et une libération sûre ; le
  backend ne couvre pas SDL/hidraw et signale cette limite.
- **Profils d'appli** : `pausable` (SIGSTOP/SIGCONT), `realtime` (jamais
  suspendu), `background`.
- **Config TOML** simple et éditable à la main, avec **mode apprentissage** du
  binding Guide.

---

## 🧱 Architecture (du plus bas au plus haut niveau)

Le projet est construit **en couches**, chacune ne dépendant que de la couche
inférieure. C'est l'ordre dans lequel il a été implémenté.

```mermaid
flowchart TD
    UI["<b>Couche 5 — UI</b><br/>home_screen · tile_row · tile_grid · dock · status_bar · overlay_menu<br/>theme · layout (responsive) · focus_controller"]
    CTRL["<b>Couche 4 — Cycle de vie</b><br/>AppController (FSM, orchestration)<br/>ProcessLauncher · AppInstance · lifecycle_state"]
    SWAY["<b>Couche 2 — Compositeur</b><br/>CompositorPort · SwayCompositor · SwayCommandClient · SwayEventClient"]
    CFG["<b>Couche 3 — Config</b><br/>LauncherConfig · Settings · MenuEntry · ConfigLoader (TOML)"]
    INPUT["<b>Couche 1 — Input</b><br/>launcher_input · launcher_input_linux · launcher_input_inputplumber · launcher_input_windows · launcher_linux_ffi"]
    FFI["<b>Couche 0 — POSIX/FFI</b><br/>PosixSignals (kill/killpg de groupe)"]

    UI --> CTRL
    CTRL --> SWAY
    CTRL --> CFG
    CTRL --> INPUT
    CTRL --> FFI
    INPUT --> FFI
    UI --> INPUT
    UI --> CFG

    style FFI fill:#0b3d4d,color:#fff
    style INPUT fill:#0b3d4d,color:#fff
    style SWAY fill:#12303a,color:#fff
    style CFG fill:#12303a,color:#fff
    style CTRL fill:#1a2a33,color:#fff
    style UI fill:#22323a,color:#fff
```

### Détail des couches et fichiers

| Couche | Rôle | Fichiers clés |
|---|---|---|
| **0 — POSIX/FFI** | Signaux de **groupe de processus** (`kill(-pgid, …)`) via `dart:ffi`, indispensables au pause/resume/close. | `packages/launcher_linux_ffi/lib/posix_signals.dart` |
| **1 — Input** | Linux : lecture `/dev/input/event*` **indépendante du focus** (FFI libc `open/read/poll`) sur une **isolate dédiée**. Windows : backend XInput chargé à la demande. Sur Legion Go (Bazzite) : backend **InputPlumber** (`launcher_input_inputplumber`, signaux D-Bus `InputEvent`, isolation par `InterceptMode` au lieu d'un grab evdev), choisi au démarrage si `org.shadowblip.InputPlumber` est présent sur le bus système, sinon evdev. Les deux détectent le binding Guide (bouton/combo/appui long), le mode apprentissage et émettent une navigation normalisée. | `packages/launcher_input/`, `packages/launcher_input_linux/`, `packages/launcher_input_windows/`, `packages/launcher_linux_ffi/` |
| **2 — Compositeur** | Contrat `CompositorPort` (intentions : `findWindow`, `presentApplication`, `showApplication`, `showLauncher`, `wakeDisplay`, événements `onWindow`), implémenté par `SwayCompositor` (client IPC i3/sway, workspaces et syntaxe `[con_id=…]` confinés ici) ; `GamescopeCompositor` (session gamescope, Bazzite/Legion Go : appid `STEAM_GAME` par fenêtre + `GAMESCOPECTRL_BASELAYER_APPID`, plage `0x7F000000–0x7FFFFFFF` hors des appids Steam, via `launcher_gamescope` ; avec `STEAM_MULTIPLE_XWAYLANDS=1`, les fenêtres d'application sont aussi cherchées sur le second Xwayland `:N+1`, ids de fenêtre qualifiés par session) choisi quand `GAMESCOPE_WAYLAND_DISPLAY` est défini ; `UnsupportedCompositor` en repli (le lancement échoue avec un message, l'accueil reste navigable). Sélection unique dans `providers/compositor_providers.dart`. | `lib/src/lifecycle/lifecycle_ports.dart`, `lib/src/sway/sway_compositor.dart`, `lib/src/sway/sway_ipc.dart`, `lib/src/gamescope/gamescope_compositor.dart`, `packages/launcher_gamescope/`, `lib/src/lifecycle/unsupported_compositor.dart` |
| **3 — Config** | Modèle immuable + chargeur TOML (`~/.config/switch-launcher/config.toml`), persistance du binding appris. | `config/config_model.dart`, `config_loader.dart` |
| **4 — Cycle de vie** | **Source de vérité** : FSM `stopped→starting→running→pausing→paused→resuming`, registre runtime, spawn en groupe (`setsid`), corrélation fenêtre↔PID, pause/resume/close, récupération après crash. | `lifecycle/lifecycle_state.dart`, `app_instance.dart`, `process_launcher.dart`, `app_controller.dart` |
| **5 — UI** | Réplica Switch responsive, navigation, overlay pause, modales (Power, Options, fermeture de session) dans un emplacement unique ; thème, traductions et assets par `LauncherScope` ; styles centralisés dans `shared/theme/` (rôles de texte, surfaces, palette `ThemeExtension`, métriques par écran résolues une fois par `LauncherStyleScope`), aucun style composé dans les widgets (garde-fou `test/theme_debt_test.dart`). | `lib/src/features/*`, `lib/src/shared/` |
| **Jeux** | Contrat `GameLibraryPort` (racines du navigateur, sous-dossiers, scan des jeux, argv de lancement) ; base `FileSystemGameLibrary` (parcours `dart:io`, la plateforme déclare ce qu'est un jeu via `isGame`/`isGameDirectory`), `LinuxGameLibrary` (ELF/scripts +x, `.exe` via `exe_runner`), `WindowsGameLibrary` (`.exe`), `MacOsGameLibrary` (`.app`) et repli `UnsupportedGameLibrary`. Règles communes (programmes écartés, dossiers ignorés, titres) dans `game_scanner.dart`. Sélection unique dans `gameLibraryPortProvider`. | `lib/src/features/games/`, `lib/src/providers/game_library_providers.dart` |
| **Sources d'applications** | Contrat `AppSourcePort` (scan hors ligne, argv de lancement, jaquette), `SteamLibrary` (parseur VDF/ACF, outils exclus, cache `librarycache`), `FlatpakApps`, `DesktopEntries`, `EmulatorLibrary` (systèmes et émulateurs en données : `EmulatedSystem`), (base commune `DesktopFileSource`, `Exec` freedesktop sans shell), repli `UnsupportedAppSource`. Environnement (`HOME`, `XDG_*`) injecté via `SourceEnvironment`. Sélection unique dans `appSourcePortsProvider`. | `lib/src/features/catalog/application/app_source_port.dart`, `…/sources/`, `lib/src/providers/app_source_providers.dart` |
| **Barre d'état** | Contrat `BatteryPort` (`BatteryStatus`) : `LinuxBattery` (UPower `DisplayDevice` via `dbus`, source injectée `UPowerSource`), repli `UnsupportedBattery` (`lib/src/features/battery/`, `lib/src/providers/battery_providers.dart`). Contrats `NetworkPort` (`NetworkStatus` : filaire, Wi-Fi + qualité, hors ligne, inconnu) et `ControllerBatteryPort` (`ControllerBattery`) ; implémentations Linux `LinuxNetwork` (route par défaut, `/sys/class/net`, `/proc/net/wireless`) et `LinuxControllerBattery` (`/sys/class/power_supply`, portée `Device`, manettes reconnues à `BTN_GAMEPAD`/`BTN_JOYSTICK`), replis `UnsupportedNetwork`/`UnsupportedControllerBattery`. Interrogés à intervalle fixe tant que la barre est affichée ; horloge injectée par `clockProvider`. | `lib/src/features/network/`, `lib/src/features/controllers/`, `lib/src/providers/network_providers.dart`, `lib/src/providers/controller_battery_providers.dart` |
| **Système** | Contrat `SystemInfoPort` (`SystemInfo` : machine, système, noyau, uptime, disque) ; implémentation Linux `LinuxSystemInfo` (`/proc/sys/kernel/*`, `/etc/os-release`, `/proc/uptime`, `df -P -k`) et repli `UnsupportedSystemInfo`. Sélection unique dans `platformSystemInfo()`. | `lib/src/features/system/`, `lib/src/providers/system_providers.dart` |
| **Audio** | Contrat `SoundOutputPort` + implémentation Linux `LinuxSoundOutput` (ALSA via `launcher_linux_ffi`) et repli muet ; synthèse et mixage sur un isolate. Sélection unique dans `platformSoundOutput()`. | `lib/src/features/audio/`, `lib/src/providers/audio_providers.dart` |
| **Shell** | Câble tout : charge la config, démarre l'input, connecte Sway, choisit la surface qui reçoit chaque touche (modale, Guide, route) ; une classe par surface traduit la touche en intentions. | `lib/main.dart`, `lib/src/app/shell/` |

### La séquence « bouton Guide » (le cœur du projet)

1. L'isolate evdev capte le binding **même si une appli est au premier plan**.
2. `AppController` vérifie le profil de l'appli active :
   - **`pausable`** → `SIGSTOP` sur le **groupe** de processus (CPU ≈ 0, état
     conservé), `swaymsg workspace 1`, affichage de l'overlay.
   - **`realtime`/`background`** → **pas** de `SIGSTOP` ; on applique l'action
     configurée (retour menu, déconnexion propre, fermeture).
3. Le menu affiche *Reprendre* pour une locale pausée. Son en-tête rappelle la jaquette de l’application, son nom et depuis
   quand la session est en pause (« En pause depuis 12 min », remis à jour
   toutes les 30 s) ; les rappels **B**
   *Retour* et **A** *Valider* sont dans le panneau, sous une ligne de
   séparation, et non plus posés dessous où ils croisaient les pastilles du
   dock. *Retour à l’accueil* conserve la session et maintient l’isolation.
4. Sur *Reprendre* → retour sur le workspace de l'appli,
   focus, puis libération des entrées après neutralisation.

Une session conservée sur l’accueil se place en première tuile. L’accueil
reste navigable, mais aucune tuile ne démarre une deuxième application sans
confirmation : **A** sur une autre application demande de fermer la session
(*Annuler* est sélectionné par défaut, si bien qu’un double appui ne perd
rien) ; *Fermer et démarrer* ferme la session puis lance l’application
choisie, et si la fermeture échoue, rien n’est lancé et un message le dit.
*Paramètres* et *Alimentation* restent accessibles par le dock comme par le
menu Guide (Guide → *Alimentation* ouvre le menu Power au-dessus, **B** le
referme et rend la main au menu Guide). Paramètres ouvert
depuis le menu Guide revient au menu Guide ; Paramètres ouvert depuis le dock
revient à l’accueil.

---

## 🚀 Build & installation

> ⚠️ Le SDK Flutter et un compilateur C ne sont **pas** requis pour lire le
> code, mais le sont pour **compiler** (à faire sur la machine cible ou une
> machine de build Debian 12).

### 1. Prérequis (Debian 12)

> **Compositeurs supportés** : Sway (IPC + `gtk-layer-shell`) et gamescope (Bazzite/Legion Go, propriétés X11 via XWayland ; dépendance `libX11.so.6`, présente d'office sur Bazzite). Gamescope est choisi automatiquement si `GAMESCOPE_WAYLAND_DISPLAY` est défini ; exporter aussi `GDK_BACKEND=x11`. Sous gamescope, le runner prend lui-même la taille de l'écran (`linux/runner/screen_fit.cc`) : sans gestionnaire de fenêtres, il restait en 1280×720. Validation sur la cible : `TODO.md`.

Installation complète pour compiler, exécuter Sway/Flutter
et diagnostiquer le décodage matériel :

```bash
sudo apt install \
  sway swaybg swayidle xwayland dbus-user-session seatd foot git \
  clang cmake ninja-build pkg-config libgtk-3-dev libgtk-layer-shell-dev \
  libssl-dev libcurl4-openssl-dev libexpat1-dev \
  libavahi-client-dev libavahi-common-dev \
  libavcodec59 libavutil57 libswresample4 libsdl2-2.0-0 \
  libva2 libva-drm2 libva-wayland2 libva-x11-2 vainfo \
  mesa-va-drivers intel-media-va-driver \
  libdrm2 libgbm1 libegl1 libgles2 libevdev2 libudev1 \
  libasound2 libpulse0 dkms linux-headers-$(uname -r) \
  grim wtype
# Optionnel, pour lister aussi les .exe des dossiers de jeux (exe_runner = "wine") :
sudo apt install wine
# Flutter : https://docs.flutter.dev/get-started/install/linux
```

`grim` et `wtype` servent uniquement aux tests headless. `dkms` et les
headers sont nécessaires à l'installation de `xpadneo`. Pour AMD, conserver
`mesa-va-drivers` et utiliser le pilote VA-API adapté ; pour NVIDIA, installer
le pilote NVIDIA et son support VA-API.

Pour le décodage matériel Intel, ajouter l'utilisateur de la session au groupe
`render`, puis se reconnecter :

```bash
sudo usermod -aG render kiosk
vainfo --display drm --device /dev/dri/renderD128
```

### 2. Générer le dossier plateforme Linux + patch app_id

Le dossier `linux/` (runner GTK) est généré par Flutter, pas versionné :

```bash
flutter create --platforms=linux .
```

Puis appliquer le petit patch **`app_id = fl_launcher`** décrit dans
[`docs/linux-runner-patch.md`](docs/linux-runner-patch.md) (indispensable pour
que Sway place la fenêtre du launcher).

### 3. Compiler & déployer

Le menu Guide flottant utilise `gtk-layer-shell` et nécessite Flutter 3.47+
(la version minimale déclarée est 3.47.0). Sans `libgtk-layer-shell-dev`, le
build conserve un fallback mono-vue testable ; ce fallback ne prouve pas la
superposition. La matrice de transitions et les limites d'isolation input sont
dans [`docs/guide-window.md`](docs/guide-window.md).

```bash
# Tout d'un coup (build + binaire + fichiers système + fichiers user) :
./deploy/install.sh all

# …ou étape par étape :
./deploy/install.sh build     # flutter build linux --release
sudo ./deploy/install.sh binary   # -> /opt/switch_launcher/
sudo ./deploy/install.sh system   # autologin, xpadneo, règle udev, règle polkit
./deploy/install.sh user      # config Sway, service systemd, config.toml
```

### 4. Manette (Xbox One, Bluetooth) — driver `xpadneo`

```bash
sudo apt install dkms
git clone https://github.com/atar-axis/xpadneo && cd xpadneo && sudo ./install.sh
# xpad est blacklisté par deploy/modprobe/xpadneo.conf
```

Pour l'adaptateur officiel 2.4 GHz (multi-manettes) : utiliser
`xone` à la place — voir §7 de la spec.

### 5. Activer la session kiosk

```bash
# En tant que kiosk :
systemctl --user enable switch-launcher.service
# Ajouter deploy/getty/bash_profile.snippet à ~/.bash_profile (lance Sway sur tty1)
sudo systemctl daemon-reload   # pour l'autologin getty
```

Au prochain boot : autologin `kiosk` sur tty1 → Sway → launcher plein écran.

### Bazzite (Legion Go) : session de jeu dédiée

Le launcher remplace le client du mode jeu de Bazzite (OpenGamepadUI + Steam) :
`gamescope-session-plus` lit en dernier
`~/.config/gamescope-session-plus/sessions.d/ogui-steam`, où
`deploy/bazzite/ogui-steam` fixe `CLIENTCMD` sur le launcher et
`GDK_BACKEND=x11`. Steam ne démarre qu'au lancement d'un jeu Steam.

```bash
# bundle déjà copié dans ~/.local/lib/switch-launcher (docs/legion_go_runbook.md)
./deploy/install.sh bazzite         # active la session dédiée + entrée « Switch Launcher » du bureau
steamosctl switch-to-game-mode      # l'ouvre maintenant
./deploy/install.sh bazzite-remove  # rend le mode jeu d'origine
```

Si le launcher échoue au démarrage plusieurs fois de suite, la session de
Bazzite bascule d'elle-même sur le bureau (`short_session_recover`).

#### Remise en place après une réinitialisation de la console

Rien n'est installé au niveau du système : pas de `sudo`, pas de paquet, pas
de `rpm-ostree`. Tout tient dans le dossier personnel de l'utilisateur
(`thomas`). Le launcher s'appuie sur ce que l'image `bazzite-deck` fournit
déjà : `gamescope-session-plus`, steamos-manager, InputPlumber, UPower, logind,
`wpctl`, `libX11`. Les commandes exactes sont dans
[`docs/legion_go_runbook.md`](docs/legion_go_runbook.md).

Ce qu'il faut remettre :

| Élément | Emplacement sur la console | Comment |
|---|---|---|
| Binaire (bundle Flutter) | `~/.local/lib/switch-launcher/` | build sur le serveur Debian 12, puis copie (runbook §2–3) |
| Session de jeu dédiée | `~/.config/gamescope-session-plus/sessions.d/ogui-steam` | `deploy/bazzite/ogui-steam` (`install.sh bazzite` ou runbook §3 bis) |
| Retour depuis le Bureau | `~/.local/share/applications/switch-launcher.desktop` et `~/Desktop/switch-launcher.desktop` (exécutable) | `deploy/bazzite/switch-launcher.desktop`, posé par `install.sh bazzite` |
| Configuration | `~/.config/switch-launcher/config.toml` | à sauvegarder ; recréée par défaut au premier lancement sinon |
| Historique des lancements | `~/.local/state/switch-launcher/history.json` | facultatif (ordre des tuiles) |
| Cache des icônes | `~/.cache/switch-launcher/` | jetable, reconstruit |

Prérequis côté Bazzite, normalement déjà en place sur une image neuve :

- autologin SDDM sur la session de jeu : `/etc/sddm.conf.d/zz-holo-autologin.conf`
  contient `Session=gamescope-session-ogui-steam.desktop` ;
- mode de démarrage « jeu » : `steamosctl get-default-login-mode` répond
  `game` (sinon `steamosctl set-default-login-mode game`) ;
- Steam installé et **connecté une première fois depuis le Bureau** : le mode
  jeu ne montre plus l'interface de Steam, qui ne démarre qu'en arrière-plan
  pour lancer un jeu (`steam -silent steam://rungameid/<id>`).

Ordre conseillé : se connecter à Steam en mode Bureau, copier le bundle,
installer les deux fichiers de `deploy/bazzite/`, remettre `config.toml`, puis
`steamosctl switch-to-game-mode`. Pour revenir au mode jeu d'origine
(OpenGamepadUI + Steam), supprimer le fichier de session
(`install.sh bazzite-remove`).

---

## 🎛️ Utilisation & contrôles

| Entrée | Action |
|---|---|
| **←/→** (D-pad / stick) | Déplacer la sélection dans la rangée |
| **↓ / ↑** | Descendre au dock / remonter aux tuiles ; dans un dossier ouvert, rangée de tuiles suivante / précédente |
| **A** | Lancer/activer ; sur la session conservée (première tuile) : la reprendre ; sur une autre appli pendant une session : demander de la fermer |
| **B** | Retour (dans le menu : reprise rapide) |
| **X** | Menu *Options* de la tuile : informations, retirer de la liste, fermer le logiciel |
| **Y** | Épingler / détacher la tuile des favoris (rangée *Favoris*) |
| **L/R** ou **+/−** | Changer de section (rappel en bas à gauche) ; dans *Tous les logiciels* : changer le filtre de la grille |
| **Guide** (configurable) | Overlay pause / retour menu |
| **Legion L** (`ui_guide`) / **Legion R** (`ui_quick`, touche *menu rapide*, `F1` au clavier) | Legion Go sous InputPlumber : L ouvre le Guide, R ouvre le **menu rapide**, à l'accueil comme pendant une appli (sans la mettre en pause). En jeu, InputPlumber ne capte que le Guide : R arrive sur sa manette virtuelle *Microsoft X-Box 360 pad* (nom exact ; celles de Steam finissent par un numéro) sous forme de Guide + A, que le launcher lit sans grab (le jeu voit donc aussi Guide + A) |
| **Volume +/−** (bascule de la Legion Go) | ±5 % du volume système (`wpctl`), sur tous les écrans et pendant une appli. Lus sans grab sur *AT Translated Set 2 keyboard* (hors InputPlumber), ou `ui_volume_up/down` d'InputPlumber |
| **Écran tactile** (ou souris) | Comme sur la console : un appui sélectionne une tuile, un bouton du dock, une catégorie, une ligne ou une entrée de menu, un second appui sur l'élément sélectionné vaut **A**. Les rappels de boutons dessinés (**B** Retour, **A**, **L**/**R**…) sont touchables, ce qui donne le retour arrière ; un balayage fait défiler la rangée (horizontal) ou la grille d'un dossier (vertical). Menu rapide : sur la ligne sélectionnée, moitié gauche = ←, moitié droite = →. Chevrons d'un réglage numérique en cours = ←/→. |

**Menu rapide** (`features/quick_menu/`) : panneau à droite avec *Luminosité*,
*Volume*, *Profil de performance* et *Limite de puissance (TDP)* ; ↑/↓ change de
ligne, ←/→ règle, **B** ou Legion R referme. Une ligne que le système ne sait pas
piloter est grisée (« Indisponible »), le TDP n'apparaît que si steamos-manager
expose son interface (profil `custom`). Contrat `QuickSettingsPort` ;
implémentation Linux : steamos-manager (D-Bus session) pour profil/TDP, logind
`Session.SetBrightness` + lecture `/sys/class/backlight` pour la luminosité,
`wpctl` pour le volume ; repli `UnsupportedQuickSettings`. Les touches lues
sans grab passent par le contrat `PassiveKeySource` (`launcher_input`),
implémenté par `EvdevPassiveKeySource` (`launcher_input_linux`, isolate,
règles nom de périphérique → codes) et injecté dans le service InputPlumber. Le backend evdev
n'émet jamais la touche menu rapide ; un binding configurable reste à écrire
(voir `TODO.md`). Dépendances système : `wpctl` (PipeWire), steamos-manager.

**Veille de l'écran** (`features/idle/`) : les bureaux ne comptent pas la
manette comme une activité, et InputPlumber en mode d'interception ne la
montre même plus au compositeur. Chaque appui est signalé au contrat
`ScreenIdlePort` ; sous Linux, `LinuxScreenIdle` tient une inhibition
`org.freedesktop.ScreenSaver` (D-Bus session : KDE, GNOME…) et la rend 60 s
après le dernier appui, pour que les délais de veille du bureau reprennent.
Sans ce service (session gamescope), rien n'est fait.

Pendant le démarrage, un voile nomme l'application et l'accueil est gelé : les
touches sont ignorées jusqu'à ce que la fenêtre soit prise (ou que le délai
`launch_timeout_ms` expire, la session repassant alors la main à l'accueil).
Tant que la fenêtre n'est pas apparue, **B annule** le démarrage : SIGTERM
au groupe de processus, puis SIGKILL après `close_timeout_ms`.
Un jeu Steam ou un `.exe` lancé par `exe_runner` a 3 minutes : Proton peut
y créer son préfixe ou se télécharger au premier lancement. Un tel `.exe` est
suivi par son arbre de processus, pas par son groupe : le conteneur de Proton
(pressure-vessel) démarre le jeu dans sa propre session.

Le dock donne aussi accès à *Bibliothèque* (première pastille : **A** ouvre la
grille *Tous les logiciels*, filtre *Tout*, comme la tuile en bout de rangée ;
**B** revient à l'accueil), *Manettes*, *Paramètres* et *Alimentation* :
**A** sur la pastille Power ouvre le menu *Veille / Redémarrer / Éteindre*,
**B** le referme sans rien exécuter. *Veille* part tout de suite ; *Redémarrer*
et *Éteindre* ouvrent une confirmation (*Confirmer : Éteindre*, *Annuler* /
*Oui, éteindre*) où **A** sur *Annuler* — la ligne par défaut — ne fait rien et
**B** referme la confirmation sans revenir au menu Power. Le menu Guide expose la même entrée
*Alimentation*.

**X** sur une tuile (application ouverte ou non) ouvre le menu *Options* :
*Informations* (source, type, profil, commande, identifiant), *Retirer de la
liste* (la tuile disparaît, l’entrée reste dans `config.toml` et revient en
supprimant son id de `hidden_entries`), et *Fermer le logiciel* — cette ligne
n’apparaît que si la tuile est l’application en cours, session conservée
comprise.

**Y** épingle la tuile sélectionnée dans les favoris. La rangée *Favoris*
passe en tête (elle disparaît si elle est vide) et l'étoile marque les tuiles
concernées ; sur le dock ou sur un dossier, **Y** sonne la butée. Les ids
épinglés sont conservés dans `favorite_entries`, dans l'ordre où ils ont été
ajoutés (la rangée les trie par dernier lancement, cet ordre départageant les
tuiles jamais lancées) ; un id qui ne correspond plus à aucune application (entrée supprimée) est ignoré plutôt que de laisser un trou. *Retirer de la
liste* (X) détache aussi la tuile des favoris.

*Paramètres › Apparence › Tuiles par rangée* se règle à la manette : **A**
garde le focus sur la ligne (chevrons autour de la valeur), **←/→** retirent
ou ajoutent 1, **L/R** 10, entre 6 et 100 (butée sonore aux bornes). **A**
enregistre la valeur, **B** remet la valeur enregistrée ; ↑/↓ et le changement
de catégorie sont bloqués tant que la ligne a le focus. L'accueil n'est mis à
jour qu'à la validation.

Une ligne de Paramètres dit ce qu'elle contient sans le nommer : les réglages
marche/arrêt (*Effets sonores*, *Date*, *Réseau*, *Batterie des manettes*) affichent un interrupteur, la *Couleur d'accentuation* sa
pastille, le *Volume* une barre de niveau suivie du pourcentage, la *Forme des
tuiles* un rectangle au rapport choisi, et toute valeur qui défile d'une liste
se cadre de chevrons `‹ valeur ›` quand la ligne a le focus.

*Paramètres › Apparence › Taille de l'interface* se règle de la même façon :
**←/→** par pas de 5 %, **L/R** de 25 %, de 75 à 150 %. **A** l'applique à
tous les écrans, sans redémarrage.

*Paramètres › Apparence › Barre d'état* : *Horloge* passe de *24 heures* à
*12 heures* puis *Masquée* ; *Date*, *Réseau* et *Batterie des manettes*
s'affichent ou se masquent. Un élément masqué n'est plus interrogé.

*Paramètres › Manettes* : *Bouton Guide* lance l'apprentissage du bouton ;
*Manettes connectées* (compte) ouvre la page *Manettes* (**B** revient à
l'accueil).

*Paramètres › Profil* : *Nom* rappelle le `user_name` de la configuration
(modifiable à la main seulement, faute de clavier virtuel) ; *Image de profil*
défile *Automatique*, les six couleurs prédéfinies puis revient à
*Automatique* ; *Choisir une image…* ouvre le navigateur de dossiers en mode
image — les images du dossier d'abord, puis ses sous-dossiers, sans ligne
*Utiliser ce dossier* : **A** sur une image l'enregistre et referme le panneau,
**B** remonte puis referme.

*Paramètres › À propos* (lecture seule ; chaque ligne prend le focus pour faire défiler la page) :
version, nom de la machine, système (`PRETTY_NAME` de `/etc/os-release`),
noyau, « démarré depuis » (uptime), espace disque libre et total (en Go, via
`df -P -k /`), taille de l'écran en pixels et adresse IP locale. Tout vient du
port `SystemInfoPort` (implémentation Linux `LinuxSystemInfo`), sauf la taille
de l'écran, que seule la fenêtre connaît ; ce qu'un backend ne sait pas lire
s'affiche « Inconnu » plutôt que de disparaître.

*Paramètres › Jeux* : **A** sur *Dossiers de jeux* ouvre le panneau des
dossiers. Dans la liste, **A** sur *Ajouter un dossier…* ouvre le navigateur et
**A** sur un dossier le retire (les fichiers ne sont pas touchés). Dans le
navigateur, **A** entre dans le dossier sélectionné ou, sur *Utiliser ce
dossier*, ajoute le dossier affiché ; **B** remonte d'un niveau, puis revient
aux emplacements, puis à la liste, puis ferme le panneau. *Analyser à nouveau*
relance le scan (après avoir copié un jeu, par exemple) et annonce le nombre de
jeux trouvés ; *Jeux détectés* et *Jeux Windows (.exe)* (`Natif`, le
lanceur configuré ou `Désactivés`) sont informatifs.

*Paramètres › Applications* : **A** sur *Applications ajoutées* ouvre le panneau.
**A** sur *Ajouter une application…* ouvre le navigateur en mode fichier (les
fichiers lançables du dossier d'abord, puis ses sous-dossiers, sans ligne
*Utiliser ce dossier*) ; **A** sur un fichier l'ajoute et revient à la liste,
**A** sur une application ouvre son éditeur (↑/↓ lignes, **A** agit, ←/→
change l'option, **Y** retire l'image) ; **B** remonte, puis ferme le panneau.
Dans tout navigateur de fichiers, **Y** affiche ou masque les dossiers cachés.

Le binding Guide est **configurable et appris** depuis l'app (mode
apprentissage : « appuyez sur le bouton à assigner »). Préférer un **combo**
(ex. View+Menu) ou un **appui long** si l'appli lancée lit elle-même le bouton
Guide.

---

## ⚙️ Configuration

Fichier : `~/.config/switch-launcher/config.toml` (créé au premier lancement).
Exemple complet et commenté : [`config/config.example.toml`](config/config.example.toml).

```toml
[settings]
accent        = "#00E5FF"           # couleur de focus (cyan par défaut)
guide_binding = "GAMEPAD_BTN_MODE"  # ou "combo:0x13a+0x13b", "long:0x13c@600"
app_workspace = 2

[[menu]]
name = "Media"
[[menu.entry]]
id           = "retroarch"
title        = "RetroArch"
icon         = "icons/retroarch.png"   # relatif au dossier de config
exec         = "retroarch"
profile      = "pausable"              # pausable | realtime | background
guide_action = "pause_menu"            # pause_menu | open_menu | background | disconnect | close
```

- `sound_effects = false` coupe les sons, `sound_volume` (0.0–1.0) règle leur
  niveau (aussi réglable dans Paramètres › Apparence), `sound_device` choisit
  la sortie (un PCM ALSA sur Linux, `default` par défaut, lu au démarrage). Pour écouter les
  sons sans l'interface : `dart run tool/play_sounds.dart [move|boundary|select|back|launch|menuOpen|menuClose|section]`
  (`--wav <dossier>` les exporte en WAV, `--device <pcm>` choisit la sortie
  ALSA).
- Les applications ajoutées dans Paramètres › Applications s'écrivent comme
  des `[[menu.entry]]` dans la première section `[[menu]]` (créée, `Apps`, si
  aucune). Leur `id` (`manual-<nom>-<hash du chemin>`) est dérivé du fichier ;
  argv fixe : le fichier lui-même, `[exe_runner, fichier]` pour un `.exe`, le
  `Exec` pour un `.desktop`.
- `id` est **stable et unique** ; `pid/pgid/con_id/state` sont uniquement du
  runtime, jamais persistés.
- `folder_sources` (`["pcGames", "mine"]`) regroupe les applis en tuiles
  dossier ; vide par défaut. Valeurs : `steam`, `emulation`, `pcGames`
  (*Jeux PC*), `applications` (Flatpak et `.desktop`), `mine` (*Mes ajouts*) ;
  les anciens `local`, `flatpak` et `desktop` sont encore compris. Même réglage dans Paramètres › Apparence › Écran
  d'accueil.
- `home_order` (`recent` par défaut, `config`) : ordre des rangées, des
  dossiers et des favoris — dernier lancement d'abord, ou ordre de la config.
  Même réglage dans Paramètres › Apparence › Écran d'accueil (*Ordre des
  tuiles*).
- `home_row_limit` (`12` par défaut, de `6` à `100`, ramené dans ces bornes) :
  nombre de tuiles d'une rangée avant la tuile *Tous les logiciels*. Même
  réglage dans Paramètres › Apparence › Écran d'accueil (*Tuiles par rangée*).
- `game_folders` (`["/home/kiosk/Jeux"]`) liste les dossiers de jeux, dans
  l'ordre d'ajout ; vide par défaut. Même réglage dans Paramètres › Jeux.
- `exe_runner` (vide par défaut) : sous Linux, l'exécutable qui lance un `.exe`
  (`wine`, `umu-run`, un script qui fixe `WINEPREFIX`…) ; vide, les `.exe` ne
  sont pas listés. Argv `[exe_runner, <chemin du .exe>]`, jamais un shell.
  Avec `umu-run`, le launcher ajoute `WINEPREFIX=~/Games/umu/<dossier du jeu>`
  (un préfixe par jeu), `GAMEID=umu-default` et `PROTONPATH=GE-Proton`
  (dernière GE-Proton, téléchargée par umu au premier lancement), sauf si
  `PROTONPATH` est déjà dans l'environnement du launcher.
  Ignoré sous Windows et macOS.
- `fsr4_upgrade` (`false`) : avec `exe_runner = "umu-run"`, demande à Proton
  de remplacer FSR 3.1 par FSR 4 (`PROTON_FSR4_UPGRADE=1` et
  `PROTON_FSR4_RDNA3_UPGRADE=1`, variante INT8 pour RDNA 3). Le jeu doit
  proposer FSR 3.1. Paramètres › Jeux › *FSR 4 dans les jeux Windows*.
- `source_steam` (`true`), `source_flatpak` (`true`), `source_desktop`
  (`false`, un poste de bureau liste des dizaines d'outils système),
  `source_emulation` (`true`) : sources d'applications installées affichées
  dans le catalogue. Même réglage dans
  Paramètres › Jeux, avec une ligne *Actualiser les applications*.
- `close_steam_after_game` (`true`) : fermer le client Steam quand le jeu
  qu'il a démarré se termine (Steam n'est lancé qu'à la demande). Réglage
  persistant, pas encore appliqué par le cycle de vie.
- `hidden_entries` liste les tuiles retirées par le menu *Options* (`local:<id>`,
  `games:<chemin du jeu>`, `steam:<appid>`, `flatpak:<appid>`,
  `desktop:<fichier>`) ; vide par défaut. Supprimer une entrée de cette
  liste fait revenir la tuile au prochain démarrage.
- `favorite_entries` liste les tuiles épinglées avec **Y** (`local:<id>`,
  `games:<chemin du jeu>`), dans l'ordre où elles ont été épinglées ; vide par
  défaut. Retirer un id détache la tuile, il n'y a rien d'autre à écrire.
- `ui_scale` (`1.0` par défaut, de `0.75` à `1.5`, ramené dans ces bornes) :
  taille de toute l'interface, en plus de l'adaptation à la hauteur de l'écran.
  Même réglage dans Paramètres › Apparence (*Taille de l'interface*).
- `user_name` (`"Kiosk"`) est le nom affiché à côté de l'avatar ; `avatar`
  (absent par défaut) choisit l'image de profil : absent, l'initiale sur une
  couleur dérivée du nom ; `"#RRGGBB"`, l'initiale sur cette couleur ; tout
  autre chemin, une image (relative à la config, résolue comme `icon`). Même
  réglage dans *Paramètres › Profil*.
- Barre d'état : `show_clock` (`true`), `clock_format` (`"24h"` par défaut,
  `"12h"`), `show_date` (`false`), `show_network` (`true`),
  `show_battery` (`true`, sans effet sans batterie),
  `show_controller_battery` (`true`). Mêmes réglages dans *Paramètres ›
  Apparence › Barre d'état*.
- Dock : `show_desktop_button` (`true`) affiche le bouton *Bureau* là où une
  session de bureau existe (steamos-manager, Bazzite). Même réglage dans
  *Paramètres › Apparence › Dock*.
- Pas de shell implicite : `exec` et `args` sont passés séparément (§11).

---

## 🧪 Tests

Logique pure testée sans matériel ni Sway :

```bash
dart run tool/check.dart
```

La commande enchaîne le contrôle de formatage (`dart format --output=none
--set-exit-if-changed`, qui ne réécrit jamais un fichier), l'analyse, les tests
Dart des paquets et ceux de l'application : un fichier mal formaté fait échouer
le contrôle avant même l'analyse.

Couverture : parsing/round-trip des **bindings** + détecteur + apprentissage,
**FSM** et orchestration Guide (pause locale, client temps réel sans
suspension, session conservée), parsing **config** TOML, recherche dans l'**arbre Sway**,
navigation Settings/home, **menu Power** (argv de chaque backend, repli
`UnsupportedPower`, refus remonté), **menu Options** de tuile (sélection,
panneau d’informations, retrait persistant filtré du catalogue), **favoris**
(round-trip TOML, rangée dédiée, étoile sur la tuile, Y sur dossier/dock sans
effet), **historique de lancement** (fichier d'état aller-retour, fichier
absent ou abîmé = vide, enregistrement au passage en `running` une fois par
exécution, depuis le shell ; tri des rangées, dossiers et favoris ; coupure à
la limite + *Tous les logiciels* qui ouvre tout le catalogue ; curseur qui suit la
tuile lancée), **filtres de *Tous les logiciels*** (appartenance, cycle qui saute
les filtres vides, ancienne clé `all_software_sort` ignorée, L/R dans la
grille sans changer de section, retour à *Tout* à la réouverture), **ordre de la
config** (`home_order` : round-trip TOML, rangées, dossiers et favoris
immobiles, grille *Tous les logiciels* qui suit encore l'historique, bascule
depuis Paramètres), **limite des rangées** (`home_row_limit` : bornes 6–100
au chargement, round-trip TOML, coupure ; réglage à la manette : A pour
prendre la ligne, ←/→ ±1, L/R ±10, butées, ↑/↓ et catégories bloqués, A qui
enregistre, B qui annule, A sans changement qui n'écrit rien), **session conservée** (première tuile sans doublon, pastille,
libellé « Reprendre », curseur conservé à l’arrivée/au départ de la session,
confirmation *Fermer le logiciel ?* : Annuler par défaut, fermer puis lancer,
échec de fermeture sans lancement), **grille de dossier** (bascule rangée→grille, déplacement par rangées,
défilement, fil d’Ariane), bootstrap et **métriques
responsive** (taille de l'interface de 75 à 150 % : tout suit l'échelle, la
rangée ne touche jamais le dock ; ligne *Taille de l'interface* à la manette :
pas de 5 %, L/R 25 %, bornes, enregistrement ; `ui_scale` ramené dans ses
bornes), **audio** (flux vers un port factice depuis l'isolate, erreurs
ALSA traduites en `SoundOutputException`, repli muet), **dossiers de jeux**
(exécutables écartés, titres, scan sur un vrai dossier temporaire avec lien
en boucle et profondeur bornée, argv Linux/Windows, jaquettes — ordre des
noms, icônes GOG/Unity, couches PNG d'un `.icns`, cache par contenu et
nettoyé —, repli
`UnsupportedGameLibrary`, round-trip TOML, rangée *Jeux* et dossier *Jeux PC*,
navigateur aller-retour, ajout/retrait à la manette depuis le shell), **barre
d'état** (réseau sur un faux `/sys` + `/proc` : filaire, Wi-Fi et qualité,
`phy80211`, hors ligne selon le support actif, route sur une interface tombée,
VPN et pont ramenés au lien physique, route IPv6 seule, arbre illisible =
inconnu, câble débranché vu au prochain événement ; batteries : manettes
gardées, clavier et batterie du portable écartés, niveau sans pourcentage,
charge, nom de repli, nœud `event*` du périphérique HID, manette connectée
vue au prochain uevent ; relecture
sur événements en temps virtuel : une relecture par rafale, rien sans
événement, sondage lent seulement quand la dernière valeur le demande, repli
sur sondage si les événements échouent ; netlink réel dans
`launcher_linux_ffi` : sockets route et uevent ouverts sur la machine, arrêt
immédiat de l'isolate par eventfd, analyse des uevents ; icônes selon l'état,
horloge 12 h et date à gauche (indépendante de l'horloge), éléments masqués,
round-trip TOML, cycle de la ligne
*Horloge*), **toasts** (sévérité conservée, un message en remplace un autre et
repousse son échéance, retrait automatique au bout de 4 s, glyphe et couleur
selon la sévérité), **profil** (parsing de la clé `avatar` — absent, `#RRGGBB`,
chemin —, round-trip TOML, image effacée qui quitte la configuration, cycle
automatique → couleurs prédéfinies → automatique, libellés traduits ; batterie
rattachée par nœud `event*` et, à défaut, par nom, manette filaire sans
entrée ; sélecteur d'image : ouverture en mode image, images avant
sous-dossiers, pas de ligne *Utiliser ce dossier*, B qui remonte puis referme,
image choisie enregistrée) et **emplacement des modales** (une seule ouverte à
la fois) et **overlay** (durée de pause par palier — sous la minute, minutes,
heures, jours —, jaquette ou icône de repli, rappels B/A
dans le panneau). Les captures headless couvrent le menu local, le
menu Power, les options de tuile (liste et informations), la rangée des favoris, la
tuile *Tous les logiciels* et sa grille filtrée, l'accueil figé pendant
un démarrage, un toast de confirmation puis un d'échec, l'overlay (jaquette et
« En pause depuis 12 min »), le dossier ouvert en grille, la barre d'état
complète (trois manettes, date, filaire, batterie la plus basse rappelée dans
le pied de page), la page *Manettes* avec une pastille de batterie par manette,
les catégories
*Paramètres › Profil* (image de profil) et son sélecteur d'image, l’accueil avec session conservée (locale en pause), la confirmation de fermeture de session et
*Paramètres › Apparence* (ligne *Ordre des tuiles*, *Tuiles par rangée* et
*Taille de l'interface* en cours de réglage, *Couleur d'accentuation* et
*Volume* sélectionnés, ligne *Horloge* de la *Barre d'état*),
l'accueil et les Paramètres
à 150 % sur un écran 720p, et *Paramètres › Jeux*
(catégorie, liste des dossiers, navigateur).

`test/theme_debt_test.dart` (sans capture) fait échouer la suite si un widget
compose un style à la main (taille de police, couleur, opacité, décoration,
rayon, ombre, `* unit`) : tout passe par `context.style`, voir
`docs/ui-architecture.md` § Thème.

Les providers dérivés d'un réglage ensemble/liste (`hiddenEntryIdsProvider`,
`favoriteEntriesProvider`, `folderSourcesProvider`, `gameFoldersProvider`,
`inputBindingsProvider`)
rendent des `ValueSet` / `ValueList` (`lib/src/shared/collections/`), comparés
par contenu : un réglage sans rapport ne reconstruit ni le catalogue ni les
bindings evdev (`test/value_collections_test.dart`).

> ⚠️ **Windows** : `test/sway_ipc_test.dart` (vrais sockets AF_UNIX) est
> ignoré sous Windows : sur Windows 11 24H2 (build 26100), il provoque un
> écran bleu `0xD1` dans `afunix.sys`. Il tourne normalement sous Linux.
> Deux garde-fous empêchent qu'un autre test le refasse : sous Windows,
> `test/flutter_test_config.dart` refuse tout socket AF_UNIX côté Dart
> (`test/support/no_unix_sockets.dart`, vérifié par
> `test/unix_socket_guard_test.dart`), et `tool/check.dart` refuse de lancer
> la suite si un test (application ou paquet) mentionne
> `InternetAddressType.unix` ou `DBusClient` sans garde `Platform.isWindows`.

---

## 🩺 Dépannage (SSH)

**Manette « morte » sous gamescope après l'arrêt du launcher** (Legion Go,
InputPlumber) : le launcher remet le mode d'interception initial à l'arrêt, y
compris sur SIGTERM/SIGINT/SIGHUP (vérifié sur la Legion Go). Un `kill -9`, un
plantage, ou la mort de gamescope lui-même (son `gamescopereaper` tue alors
le launcher sans lui laisser le temps de ranger) le laissent en mode 2 ; le
passage en mode Bureau de Bazzite remet ensuite le mode 0. Pour rendre la main à Steam :

```bash
busctl --system set-property org.shadowblip.InputPlumber \
  /org/shadowblip/InputPlumber/CompositeDevice0 \
  org.shadowblip.Input.CompositeDevice InterceptMode u 1
```

La machine est administrée en SSH (aucune interaction physique en régime
normal). Cibler le socket IPC de la session kiosk :

```bash
export SWAYSOCK=$(ls /run/user/$(id -u kiosk)/sway-ipc.*.sock | head -1)
swaymsg reload         # recharge la config Sway
swaymsg exit           # relance la session (getty relogue)
swaymsg -t get_tree    # inspecter fenêtres/workspaces (debug placement)
journalctl --user -u switch-launcher -f   # logs du launcher
```

| Symptôme | Piste |
|---|---|
| Launcher pas sur workspace 1 | `app_id` réel ≠ `fl_launcher` → vérifier le patch runner + `assign` |
| Guide non détecté | permissions `/dev/input/event*` (groupe `input` en dev, règle udev en prod) ; binding appris ? |
| Appli lancée sans fenêtre | timeout de démarrage → état `failed`, groupe nettoyé ; voir logs |
| Appli gelée après crash launcher | récupérée au redémarrage (`recoverOrphans` → `SIGCONT`) |
| Jeu Linux qui ne démarre pas | bit exécutable posé ? partition montée `noexec` (fréquent pour les clés USB) ? dépendances du binaire (`ldd <jeu>`) ; la sortie du jeu est dans les logs du service |
| Jeu `.exe` qui ne démarre pas | `wine` installé (`apt install wine`) ou `exe_runner` pointant vers un exécutable présent dans le `PATH` du service : `setsid` démarre puis échoue (`setsid: failed to execute wine` dans les logs) et le lancement finit en timeout |
| Jeu absent de la rangée *Jeux* | dossier dans `game_folders` ? sous Linux : fichier +x avec en-tête ELF ou `#!`, extension acceptée, `exe_runner` défini pour un `.exe` ? exécutable à plus de 6 niveaux, dans un dossier caché ou écarté (installeur, redist, `lib`, `jre`, `drive_c/windows` et programmes fournis par Wine d'un préfixe) ? *Paramètres › Jeux › Analyser à nouveau* |
| Jeu sans jaquette | image nommée `cover`/`poster`/`boxart`/`folder`/`icon` ou comme le jeu, dans son dossier ou à côté de l'exécutable ? vrai PNG/JPEG/WebP (l'en-tête compte, pas l'extension), moins de 16 Mio, pas un fichier caché ? une nouvelle image n'est vue qu'au scan suivant (*Analyser à nouveau*) |
| Icône réseau absente ou fausse | `cat /proc/net/route` : une route par défaut (`00000000`) sur l'interface attendue ? `ls /sys/class/net/<if>` : `wireless/` ou `phy80211` pour le Wi-Fi ; les crans viennent de `/proc/net/wireless` |
| Texte flou | `swaymsg -t get_outputs` : `scale` doit valoir 1 (`output * scale 1` dans `deploy/sway/config`). La taille se règle dans *Paramètres › Apparence › Taille de l'interface*, pas avec l'échelle de Sway |
| Icône réseau ou batterie en retard | `ip monitor link route` et `udevadm monitor --kernel --subsystem-match=power_supply` montrent ce que le noyau notifie ; « No change events » dans les logs = netlink indisponible, repli sur sondage (5 s / 15 s) |
| Batterie de manette absente | `grep . /sys/class/power_supply/*/{type,scope,capacity}` : le pilote doit exposer une batterie de portée `Device` (xpadneo le fait ; une manette en USB n'en a en général pas) |
| Batterie dans la barre d'état mais pas sur la page *Manettes* | le rattachement passe par `ls /sys/class/power_supply/<fourniture>/device/input/*/event/` : sans nœud `event*` (ou avec un nom différent de `/dev/input/eventN`), la batterie reste listée dans la barre d'état et n'est associée à aucune manette |
| Menu Power sans effet | `systemctl suspend` refusé : vérifier `/etc/polkit-1/rules.d/50-switch-launcher.rules` (installé par `install.sh system`), le relancer via `sudo systemctl restart polkit`, et tester à la main en tant que `kiosk` |

---

## 🗺️ État & roadmap

Implémenté (structure complète, couches M0→M6) :

- ✅ Couches 0→5 + shell câblé, config TOML, IPC Sway, FSM cycle de vie,
  input evdev/FFI, UI réplica responsive, overlay pause, fichiers de déploiement
  (Sway, systemd, udev, xpadneo), tests unitaires de la logique.

À valider **sur cible** (matériel requis) :

- 🔬 Corrélation PID↔fenêtre Sway avec RetroArch (Wayland/XWayland).
- 🔬 Superposition `gtk-layer-shell` au-dessus d’un fullscreen sous Sway,
  avec changement de workspace évité.
- 🔬 Jeux des dossiers de jeux : association fenêtre↔PID (natifs Wayland/
  XWayland, Wine), pause `SIGSTOP` du groupe et fermeture propre, jeux à
  lanceur (`start.sh` GOG).
- 🔧 Découverte input par `ioctl(EVIOCGBIT)` + hotplug udev, panneau Paramètres
  in-app, fond vidéo (M7).

---

## 📁 Structure du dépôt

Architecture des packages : [workspace monorepo](docs/monorepo.md). Organisation des écrans et modèles : [architecture UI](docs/ui-architecture.md).

```
switch_launcher/
├── lib/
│   ├── main.dart                 # shell : câblage de toutes les couches
│   └── src/
│       ├── sway/sway_ipc.dart          # Couche 2 : client IPC Sway
│       ├── sway/sway_compositor.dart   # Couche 2 : CompositorPort pour Sway
│       ├── config/                     # Couche 3
│       ├── lifecycle/                  # Couche 4 (FSM, AppController)
│       ├── app/                        # routeur, shell (routage des touches par surface)
│       ├── features/                   # home, catalog, audio, settings, controllers, overlay,
│       │                               # power, options, session_switch, games, profile, network
│       ├── providers/                  # injection et sélection des backends par plateforme
│       └── shared/                     # thème (shared/theme : palette, texte, surfaces, métriques par écran), scope, modales, layout, assets, notifications
├── assets/
│   ├── icons/                    # visuels par défaut
│   └── fonts/                    # Nunito (OFL), police de l'interface
├── packages/
│   ├── launcher_input/           # contrats et logique Dart pure
│   ├── launcher_linux_ffi/       # appels natifs Linux
│   ├── launcher_input_linux/     # backend evdev et isolate
│   ├── launcher_input_inputplumber/ # backend InputPlumber (D-Bus)
│   ├── launcher_input_windows/   # backend XInput Windows
│   └── launcher_gamescope/       # contrat X11Session + FFI libX11 (gamescope)
├── tool/check.dart               # validation du workspace
├── pubspec.yaml                  # application et workspace Pub
├── pubspec.lock                  # résolution partagée
├── AGENTS.md                     # build, tests, golden, tenue de la doc
├── TODO.md                       # points ouverts et dette connue
├── test/                         # tests Flutter de l'application
├── config/config.example.toml    # config commentée
├── deploy/                       # Sway, systemd, getty, udev, polkit, modprobe, install.sh
└── docs/                         # SPEC.md + patch runner Linux
```

---

*Références : Nintendo Switch (visuel), Pegasus (qualité/assets), Flex Launcher
(philosophie de config). Assets libres/personnalisés — aucun asset propriétaire
Nintendo.*
