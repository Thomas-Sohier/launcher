# TODO

Ce fichier ne liste que ce qui reste à faire. Les éléments marqués *roadmap*
viennent d'une ancienne feuille de route, sans revérification dans le code. Ce
qui est fait est dans git ; les décisions à retenir sont dans
[`docs/archive/todo-termine.md`](docs/archive/todo-termine.md). Les bugs
constatés sont dans [`BUGS.md`](BUGS.md).

## Interface des maquettes — à valider sur la console

- [ ] Mode nuit (teinte), HDR, micro, luminosité et volume depuis les
  Paramètres.
- [ ] Palettes L4/L5/R4/R5.
- [ ] Coût du flou derrière les modales, épaisseur du texte.
- [ ] Enchaînement Guide → profil du jeu → retour.
- [ ] Limite d'images/s choisie dans la configuration de jeu : la fréquence
  d'écran suit, et revient avec la limite remise à la valeur héritée.
- [ ] Manette virtuelle choisie dans les Paramètres : appliquée par
  InputPlumber et conservée après redémarrage.
- [ ] Correctifs Wi-Fi : **A** sur le réseau en service ouvre sa page sans
  couper le Wi-Fi ; « Réassocier sur la bande choisie » ne déconnecte pas.

## Fonctionnalités manquantes

- [ ] **Échelle d'écran par jeu / appli** : changer l'échelle (scale /
  résolution de rendu gamescope) au lancement d'un jeu ou d'une appli, et la
  rétablir au retour au launcher (réglage par application, comme le profil de
  performance).
- [ ] **Jeu Steam suivi par son reaper, à valider sur la cible** : lancement
  pendant une mise à jour du client, pause/reprise (SIGSTOP de l'arbre du
  reaper, Steam intact), fermeture depuis le Guide, retour à l'accueil quand
  on quitte le jeu, fenêtre trouvée par PID de l'arbre (Proton). `ProcessPort.launch(isCancelled:)` permet d'annuler l'attente du jeu (3 min
  max), branché sur `_disposed` dans `AppController`. Refus quand
  le Steam de KDE tourne (gamescope imbriqué en mode Bureau).
- [ ] **Clavier virtuel, à valider sur la cible** : lisibilité à 150 % sur la
  Legion Go, saisie AltGr et touches mortes (^ puis e) d'un clavier physique,
  qui ne passent pas par la composition de texte du système.
- [x] **Erreurs d'ajout hors `GameLibraryException`** (`FileSystemException`…) :
  converties en `GameLibraryException` traduisibles dans `manual_application.dart`.
- [ ] **Fond vidéo** (M7, *roadmap*).
- [ ] **Plusieurs utilisateurs** : un seul profil aujourd'hui.
- [x] **Icônes automatiques** : sans `icon`, recherche dans le thème freedesktop et le `Icon=` du `.desktop` correspondant à `exec` (avant repli sur une lettre sur dégradé).
- [x] **Overscan** : `overscan_safe_area_fraction` réglable via l'écran interactif *Calibrage de l'overscan* (*Paramètres › Énergie et écran*, repères aux coins).
- [x] **Catégorie Réseau** : *Paramètres › Connexions* (Wi-Fi, Bluetooth,
  WireGuard). L'adresse IP reste dans *Informations système*.
- [x] **Gestion des applications (vague 3)** : `CatalogSourceKind.local`
  séparé en `manual` et `pcGame` avec métadonnées centralisées
  (`CatalogSourceMeta`), `manualCatalogId` partagé, détection `.exe` unifiée
  sur tous les arguments, `FileBrowserPort` extrait de `GameLibraryPort`, et
  pipeline de cache jaquettes partagé (`cacheAndPruneArtwork`).
- [x] **Simplifier `MenuEntry`** : `implements CatalogApplication` (et
  `implements CatalogSection` sur `MenuSection`) retirés au profit d'une
  conversion explicite (`toCatalogApplication()`) ; `controller_battery_providers`
  réutilise `globalTargetGamepadProvider`.
- [x] **Cache de jaquettes d'émulation** : index `URL → <sha1>.img`
  (`index.json`) dans `EmulatorLibrary` pointant vers le cache par contenu
  partagé avec les tuiles, sans doublon sur disque.
- [x] **Page Santé en français** : le backend rend des valeurs typées, que
  `HealthServiceLine` met en mots dans la langue choisie (« 3,2 Go libres
  (8 %) »).
- [ ] **Pied de page des Paramètres** : « Modifications appliquées en direct… »
  s'affiche aussi sur les pages en lecture seule (Journal, État du système,
  Statistiques d'activité).
- [ ] **Connexions, limites** : pas de réseau Wi-Fi masqué, WEP ou à identifiant
  (802.1X) ; pas d'implémentation hors Linux ni sans NetworkManager.
- [ ] **Fond d'écran** : couleur unie ou image en config seulement (assombrissement `wallpaper_dim` et flou `wallpaper_blur` gérés dans `config.toml`) ; pas encore de choix dans l'interface.
- [ ] **Navigation revue, à valider sur la console** : avec la vraie manette
  (croix et stick), à 130 %, l'aller-retour entre lignes inégales, le son de
  butée des touches sans effet, **B** depuis *Manettes* ouverte par les
  Paramètres, puis **Y** (oublier, avec confirmation) et **X** (rechercher) sur
  un appareil Bluetooth réel.
- [ ] **Rouvrir la configuration d'un jeu** : en mode debug seulement, Riverpod
  signale `setState() called during build` à la deuxième ouverture de la page
  (`gameConfigHintsProvider` lu dans un `LayoutBuilder`). Sans effet visible
  relevé ; le test d'audit l'évite en repartant d'une application neuve.
- [ ] **Options sur les tuiles dossier** : `X` y sonne la butée. Les dossiers
  restent retirables par leur propre tuile.
- [ ] **Dossiers imbriqués** : un seul niveau aujourd'hui.
- [ ] **Dossiers de jeux, limites** : pas d'icône extraite d'un `.exe`
  (ressources PE → ICO, sous Windows et via Wine), ni de l'intérieur d'une
  `.AppImage` ; pas de `WINEPREFIX` par jeu (passer par un script en
  `exe_runner`) ; pas de rescan automatique quand un disque est branché
  (*Analyser à nouveau*) ; les jeux à plusieurs exécutables (Unreal : `Jeu.sh` +
  `Jeu-Linux-Shipping`) donnent plusieurs tuiles, à masquer avec X.
- [ ] **Autres radios** dans le menu rapide (NFC, GPS…) : non traitées.
- [x] **Avertissement du compositeur en anglais** : `CompositorBootFailure`
  traduit dans `ShellController._startUp()`.
- [x] **Échec du second Xwayland sans message** : remonte
  `CompositorWarning.secondaryXwaylandUnavailable` et affiche un toast traduit.
- [ ] **Réglages sans port système**, absents de l'interface, à remettre avec
  leur port : résolution par défaut, courbe de ventilation, égaliseur des
  haut-parleurs, éclat des couleurs, zones mortes des sticks *(optionnel)*,
  connexion automatique au démarrage.
- [ ] **Ventilateur (mode silencieux / pleine vitesse)**, *bloqué côté noyau*
  (relevé du 23/12/2026) : aucun `fan*_input` ni `pwm*` sur la Legion Go
  (`yogafan` sans nœud `hwmon`). La lecture RPM et son affichage existent déjà
  dans le code. Ne rien implémenter tant qu'un pilote ne l'expose pas.
- [ ] **Vitesse de charge en jeu**, *non exposée par le noyau* (relevé du
  23/12/2026) : `/sys/class/power_supply/BATT` n'a que `charge_types` (déjà géré
  par la limite de charge) et `charge_behaviour`.
- [ ] **Mode docké : manette Bluetooth en joueur 1** : InputPlumber n'offre pas
  de réordonnancement aujourd'hui.
- [ ] **Capture d'écran sur la Legion Go** : le bouton et `LinuxScreenshot`
  (`grim` vers `~/Pictures/switch-launcher/`) existent, mais `grim` n'est pas
  installé sur Bazzite et `gamescopectl screenshot` n'existe pas sur cette
  version (relevé du 23/12/2026). Il faut une voie gamescope/PipeWire ou un
  outil installé.

## Sons

- [ ] **Écoute sur la cible** : sons vérifiés techniquement seulement
  (fréquences, durées), jamais écoutés. Ajuster dans
  `lib/src/features/audio/application/sound_synth.dart` ; audition via
  `dart run tool/play_sounds.dart`.
- [x] **Son de démarrage** : carillon synthétisé (`SoundEffect.startup`), joué une fois après le démarrage quand les effets sonores sont actifs.
- [ ] **HDMI** : la coupure du premier son n'est qu'atténuée (2,5 s de
  silence entretenu après chaque son). Le premier son après un long repos peut
  être tronqué sur certaines TV ; à mesurer sur la cible.
- [ ] **Sortie audio après passage au port** : le chemin ALSA est inchangé,
  mais le worker ouvre désormais la sortie *avant* de synthétiser les sons.
  Vérifier sur la cible que les sons démarrent toujours au boot, et qu'une
  sortie HDMI débranchée puis rebranchée est bien rouverte.

## À valider sur la cible (*roadmap*)

- [ ] **Réglages matériels avancés & VRAM dynamique (Legion Go)** : valider sur
  la console les règles udev (`deploy/udev/99-switch-launcher-legion-go.rules`)
  et les chemins sysfs (`lenovo-wmi-other` `firmware-attributes` + repli
  `ryzenadj` pour sPPT/fPPT/limite thermique, `scaling_max_freq`,
  `pp_od_clk_voltage`), la lecture VRAM+GTT (`mem_info_gtt_*`) en mode BIOS UMA
  `Auto` dans l'onglet *Performance*, le comportement d'*Auto-TDP* en jeu, et
  l'injection `DXVK_CONFIG` / `override_vram_size` (y compris Flatpak).
- [ ] **Type des sorties audio** (`pw-dump`) : sur la Legion Go, noms et icônes
  avec un casque jack, un casque Bluetooth et un DAC USB branchés.
- [ ] **Luminosité grisée sur écran externe** : sur la Legion Go, brancher puis
  débrancher l'écran, menu rapide ouvert, puis Paramètres › Apparence ouverts,
  avec *Smart dock mode* activé puis coupé.
- [ ] **Ajouter une application** : sur la Legion Go, durée de l'analyse
  (`programs: … ms` dans `launcher.log`), programmes inutiles à écarter, et
  part des applications sans image parce que leur icône n'existe qu'en SVG
  (VacuumTube par exemple).
- [ ] **Smart dock par événements du noyau (`drm`)** : sur la Legion Go, option
  activée, brancher puis débrancher un écran externe : l'écran interne s'éteint
  puis se rallume et la sortie audio suit, sans avertissement
  `LinuxExternalDisplay: no change events` dans `launcher.log`. Vérifier aussi
  en activant l'option avec l'écran déjà branché.
- [ ] **Veille et Smart dock ensemble** : sur la Legion Go, écran externe branché,
  laisser l'écran s'éteindre puis le réveiller, et refaire après une mise en
  veille de la machine : la dalle interne reste éteinte.
- [ ] **Rallumage après la mort du launcher** : sur la Legion Go, ancrée, dalle
  interne éteinte, `kill -KILL $(pgrep -x switch_launcher)` : la dalle se
  rallume, ou la session se ferme normalement. `journalctl --user -b | grep
  start-embedder` ne signale rien. Refaire avec `kill`. Puis l'éteindre à la main
  (`gamescopectl drm_sleep_internal_screen 1`) et relancer le launcher : hors
  dock elle se rallume, sur dock elle reste ou redevient éteinte. Écrire `0` sur
  un écran déjà allumé ne doit rien faire de visible.
- [ ] **Rallumage sous Sway** (`ExecStopPost=` du service) : écran éteint par
  `swayidle`, `kill -KILL` du launcher, les sorties se rallument (impossible à
  constater dans un Sway sans écran).
- [ ] **Arrêt de session avec l'embedder** : les versions installées avant le
  24/12/2026 (20 h 30) ignoraient `SIGTERM` et ne rendaient ni la manette ni les
  écrans. Après mise à jour, quitter la session vers le bureau, puis vérifier
  `termination: SIGTERM` et `termination: exit` dans `launcher.log`, et que la
  manette répond hors du launcher.
- [ ] **Embedder sous gamescope après sa refonte** : accueil, menu Guide et menu
  rapide par-dessus un jeu, ouvertures et fermetures rapprochées. Le chemin X11
  utilise maintenant `XInitThreads` et présente ses images hors verrou.
- [ ] **Embedder sous Wayland** : fermeture d'une surface *layer-shell* par le
  compositeur et retrait d'un écran, jamais provoqués avec un vrai compositeur.
- [ ] **Cadence de l'embedder** : sur la console, environ 144 images/s à 144 Hz
  sous gamescope, sans déchirement (`eglSwapInterval(0)`) ni saccade, et suivi
  d'un passage 60 / 90 / 144 Hz sans relancer. Même essai en branchant un écran
  externe.
- [ ] **Embedder sous Wayland avec deux écrans** : la fréquence, l'échelle et la
  place du Guide suivent l'écran de l'accueil (vérifié dans un Sway sans écran).
  La fenêtre du Guide reste ensuite sur l'écran où elle a été créée, tant qu'il
  est branché. À vérifier avec un vrai écran externe.
- [ ] **Menus en jeu sous gamescope, à regarder** : rien ne doit rester d'un
  menu fermé puis rouvert, ni d'un avis disparu (`SurfaceTrace` est retiré,
  vérifié seulement dans un Sway sans écran) ; un avis en jeu ne doit pas
  intercepter le toucher (en X11, sa fenêtre garde sa région d'entrée).
- [ ] **Entrées de l'embedder** : tactile de la Legion Go (XInput2 sous
  gamescope, `wl_touch` sous Sway : jamais reçu de vrai appui), souris, clavier
  AZERTY dans les champs de texte, clavier branché et retiré en marche, et
  clavier dans le menu Guide (touche tenue pendant qu'il se ferme).
- [ ] **Limites connues des entrées de l'embedder** : les touches mortes ne
  composent pas (« ^ » puis « e ») ; pas de curseur « main » ; seul le premier
  `wl_seat` est pris ; sous X11, un événement mis en file par le fil de rendu
  pendant l'attente n'est lu qu'au réveil suivant.
- [ ] **Déploiement de l'embedder seul** : sur la console, `deploy_legion.sh`
  par-dessus l'installation actuelle, puis supprimer à la main
  `~/.local/lib/switch-launcher`, qui ne sert plus. Sur un PC Debian,
  `deploy/install.sh all` (dépendances, service, menu Guide sous Sway).
- [ ] **Service sous Sway, à valider sur la cible** : `switch-launcher.service`
  est le seul lanceur, démarré et arrêté par `deploy/sway/config`. Démarrage,
  relance après plantage, `swaymsg exit` puis nouvelle session ; luminosité et
  menu Alimentation depuis un service utilisateur. Sur une installation
  existante, retirer `dbus-run-session` du `~/.bash_profile`.
- [ ] **`deploy/install.sh user`** écrase `config.toml` à chaque passage, et
  `install.sh all` écrit dans le dossier de `kiosk` sous l'utilisateur courant.
- [ ] **InputPlumber après une isolation échouée** : sur la Legion Go, après une
  ouverture du menu Guide qui expire, vérifier que le mode revient à `pass` et
  que le jeu retrouve la manette.
- [ ] **Isolation evdev reprise après un échec** : après une libération expirée
  (bouton tenu), une nouvelle ouverture du Guide reprend la captation sans
  `EBUSY`, et la fermeture suivante relâche tout.
- [ ] **Manettes détachées après veille (Legion Go)** : après déploiement de
  `2d4d599`, tester une mise en veille (`s2idle`) avec les manettes détachées
  et vérifier qu'elles reprennent sans les reclipser sur les rails. Si la
  reconnexion sans fil échoue, inspecter `/sys/bus/usb/devices/1-3/power/`
  (`persist`, `control`, `wakeup`) et envisager une règle `udev` pour
  `17ef:61eb` / `17ef:61ed` (désactiver `autosuspend`, tester `wakeup=enabled`).
- [ ] **Mini-OSD après retrait du mode daemon complet** : sur la Legion Go,
  volume, luminosité et alerte batterie en jeu avec le nouveau
  `switch-launcherd` (livré dans le bundle), et suppression de
  l'ancienne unité systemd.

- [ ] **Couches de performance, à valider sur la cible** : transitions secteur /
  batterie / mode éco pendant un jeu sur la Legion Go (brancher, débrancher,
  seuil éco, réglage à la main, retour à l'accueil).
- [ ] **InputPlumber 0.86 — gyro fallback YAML sur Legion Go** : valider le
  profil YAML généré pour le mode *Gyro fallback* (Souris / Stick droit) et
  l'absence de doublon en cible virtuelle `DualSense`.
- [ ] **144 Hz avec MAKO ×2 sur Legion Go** : valider que passer *Images/s* sur
  *Illimité* (0) ou > 60 FPS, ou lancer un jeu depuis l'accueil, remonte bien
  la dalle de 60 Hz à 144 Hz sous gamescope 3.17 (y compris avec MAKO ×2).
- [ ] **Menu rapide OptiScaler sur Prey + Luma** : valider l'écriture par
  `[Sections]` dans `OptiScaler.ini` (préservation des commentaires, clés
  tierces et fins de ligne), la prise en compte au prochain lancement et
  l'activation de *Afficher les FPS* pour confirmer FSR 3.1 en jeu.
- [ ] **Micro-animations sur la Legion Go** : fluidité (fondus de page et de
  panneau, qui passent par un calque hors écran), lisibilité du soulèvement et
  de la pression à 120-150 ms, rangée qui suit une direction maintenue.
  *Paramètres › Affichage › Animations* les coupe si l'iGPU peine.
- [ ] **Relevé des images lentes (`[frames]`)** : sur la Legion Go, vérifier que
  la fréquence annoncée est la bonne (144 Hz, ou celle limitée par gamescope) et
  qu'une image du menu Guide, dessinée dans sa propre vue, est bien comptée ;
  puis relever les écrans qui dépassent le budget.
  Relevé du 22/12/2026 : 144 Hz annoncés pour 60 réels. Le relevé prend
  désormais la fréquence de gamescope (`DisplayPerfPort.readActiveRate`) ;
  vérifier `at 60 Hz` avec la limite à 60.
- [ ] **Surimpression des menus en jeu** (`docs/guide-window.md`) :
  validée sur Nightjar les 22 et 23/12/2026 (menu rapide et menu Guide
  au-dessus du jeu). Reste à vérifier : le toucher, les avis de batterie, un
  jeu Steam, et Recompia à 15 W (avant : raster p95 37 à 92 ms, 15 à 30 images/s).
- [ ] **Écran de lancement sur la Legion Go** : fluidité du flou à valider sur
  la Legion Go (calculé une fois, puis agrandi). La barre de progression
  s'arrête désormais 12 s après que le jeu a l'écran : vérifier sur un jeu
  Steam lent à dessiner qu'elle ne se fige pas avant qu'il s'affiche, et que le
  launcher ne dessine plus rien ensuite (`[frames]` dans le journal).
- [ ] **Bouton power (Legion Go, session de jeu)** : veille depuis l'accueil
  et réveil sans rendormissement vérifiés le 21/12/2026 ; reste à vérifier
  qu'un appui pendant un jeu met bien en veille (et que le jeu reprend).
- [ ] **Radios du menu rapide (Wi-Fi, Bluetooth, mode avion)** : sur la Legion
  Go, vérifier que `nmcli radio wifi on|off` et `rfkill block|unblock
  bluetooth|all` marchent sans root depuis la session kiosque (polkit
  NetworkManager, accès à `/dev/rfkill`), que bluez rallume l'adaptateur au
  déblocage, que `rfkill list bluetooth` reflète l'état lu, et que le Wi-Fi
  revient après le mode avion. Si `rfkill` est refusé, repli à envisager :
  `bluetoothctl power on|off`.
- [ ] **Rechargement à chaud, reste à voir** : le toast *Configuration rechargée*
  et une entrée modifiée (`args`) prise au lancement suivant.
- [ ] **Second Xwayland (`STEAM_MULTIPLE_XWAYLANDS=1`)** : le launcher ouvre
  `:N+1` en plus de `$DISPLAY` pour retrouver les jeux Steam (sinon bloqué sur
  « Démarrage… »). À valider sur la cible avec `--xwayland-count 2` : le jeu
  est trouvé, passe en base layer, et la reprise/fermeture fonctionnent.
- [ ] **Tactile (21/12/2026)** : sélection/activation au doigt, rappels de
  boutons touchables, balayage de la rangée et de la grille (voir
  `docs/ui-architecture.md` §Tactile). À valider sur la Legion Go : mode
  tactile de gamescope (`--default-touch-mode 4` = transmis tel quel dans la
  session Steam ; en imbriqué, converti en clic), défilement des listes de
  Paramètres au doigt face au défilement piloté par le focus. Non couverts :
  page Manettes, panneau Dossiers de jeux, appui hors d'une modale pour la
  fermer, ouvrir le Guide ou le menu rapide au doigt.
- [ ] **Session de jeu dédiée (21/12/2026)** : `deploy/bazzite/ogui-steam`
  remplace le client du mode jeu par le launcher ; bouton *Bureau* du dock
  (steamos-manager), réglage `show_desktop_button`. À valider sur la console :
  démarrage de la session, jeu Steam lancé à froid sans Steam préalable
  (fenêtre, focus, plein écran), profil InputPlumber sans OpenGamepadUI
  (manette vue par les jeux), retour depuis l'entrée *Switch Launcher* du
  bureau. Bascule vers le Bureau validée (21/12/2026). La bascule vers le
  Bureau (et le redémarrage post-update) demande désormais confirmation et ferme
  proprement une session *En pause* avant de quitter.
- [ ] **Blindage session & diagnostic (25/12/2026), à valider sur la Legion Go** :
  - Retour automatique à `previous` par `start-embedder.sh` (2 échecs ou 60 s
    sans `boot_ok`), et fallback KDE au 3ᵉ échec sans retour possible.
  - Restauration `InterceptMode = 1` d'InputPlumber dans `cleanup()` après un
    arrêt brutal ou une sortie de session.
  - Surveillance des montages amovibles (`LinuxMountWatcher` sur `/run/media`) :
    insertion/retrait de carte microSD déclenchant le rescan Steam/dossiers et
    la mise à jour de *Stockage externe* dans *Informations système*.
  - Actions de secours in-app (*Réinitialiser la manette*, *Forcer l'arrêt de
    Steam*, *Sauvegarder la configuration*), *Journal* et *État du système*.
- [ ] **Plantage X11 au lancement d'un jeu Steam** : gestionnaire d'erreurs
  Xlib appelé depuis l'isolate d'événements. Corrigé (`NativeCallable.listener`
  appelable de tout thread), **à valider sur la cible** en lançant un jeu Steam
  dans la session dédiée. Relevé le 21/12/2026 : launcher redémarré vers 19:19:49,
  18 s après un premier lancement de SpeedRunners (cause non établie) ; au second
  lancement, erreur X11 journalisée sans plantage et jeu suivi. À la fermeture,
  `SIGCONT NOT delivered to tree` (l'arbre s'est arrêté quand même).
- [ ] **Lancement direct par scope systemd, protection mémoire & auto `umu-run` (Legion Go)** :
  valider le lancement synchrone des jeux locaux via `systemd-run --user --scope`
  (`Delegate=yes`, `OOMPolicy=kill`, `TimeoutStopUSec=5s`), la limite
  `MemoryHigh` (~85 % de la RAM), la fermeture forcée (`cgroup.kill` →
  `StopUnit` → `SIGKILL`), et la détection automatique de `umu-run` (avec repli
  `wine`) pour les jeux `.exe` quand `exe_runner` est vide.
- [ ] **Cgroup, à valider sur la Legion Go** : jeu Steam/Proton déplacé depuis
  le cgroup de Steam (pause, reprise avec le son, fermeture, Steam intact),
  jeu Flatpak gelé dans le scope de Flatpak (non essayé, Flatpak absent du
  poste de dev), veille avec un jeu en pause, passage au Bureau avec un jeu en
  pause. Commandes dans `docs/legion_go_runbook.md` § *Cgroup d'un jeu*.
- [ ] **Consommation, à valider sur la Legion Go** : contrôleur `memory` actif
  sur Bazzite, chiffres cohérents avec `systemd-cgtop --user`
  (`docs/legion_go_tests.md` § 10).
- [ ] **Consommation par jeu, à valider sur la Legion Go** : `EnergyRate` et
  `EnergyFull` d'UPower justes et assez frais (comparer à `power_now`), TDP lu en
  jeu, coût d'un relevé par minute. Un jeu enregistré à 8 W reste à 8 W au
  lancement sur batterie (`journal : set tdpWatts`).
- [x] **Calibrage guidé du TDP** (« Optimiser ce jeu ») : `app/game_tuner.dart`,
  images/s lues dans le tube `$GAMESCOPE_STATS` de gamescope.
- [ ] **Lot autonomie, reste à valider sur la Legion Go** (essayé le 27/12/2026,
  détail dans `docs/legion_go_tests.md` § 9 bis) :
  - *Économie de rétroéclairage* : règle udev installée et droits vérifiés, mais
    écriture refusée (`EBUSY`) après un passage par le Bureau : KWin y met la
    propriété DRM `adaptive backlight modulation` à `off`, et seul le
    compositeur en place peut la remettre à `sysfs`. Après un
    redémarrage, niveaux 0, 2 et 3 acceptés, sans différence visible à 10 % de
    luminosité. Gain en watts à mesurer, console au repos et plus lumineuse
    (`actual_brightness` lu à 0 en jeu, même au niveau 0 : à expliquer).
  - Mode Éco sous le seuil de batterie, veille automatique, débranchement et
    rebranchement : à faire console en main.
  - Gain en watts de la résolution de rendu sur un jeu 3D.
  - Après un plantage du launcher en jeu, la résolution de rendu reste jusqu'au
    redémarrage de la session.
- [ ] **Assistant *Optimiser ce jeu*, saccades** : il ne connaît que la moyenne
  de gamescope (300 images). Une valeur qui garde 59 images/s de moyenne peut
  saccader (1 % le plus lent à 37 au TDP retenu). Piste : durée de chaque image.
- [ ] **Profil secteur et TDP par jeu** : sur secteur, 25 W remplace toujours le
  TDP d'un jeu réglé plus bas ; à décider.
- [ ] **CPU au repos** : ~57 % d'un cœur à l'accueil, causé par la pulsation
  infinie du cadre de focus. Pulsation bornée à ~5 s après chaque arrivée du
  focus, **à mesurer sur la cible** (`top`, accueil sans entrée).
- [ ] **Réveils au repos, à valider sur la Legion Go** : volume, bouton power et
  bouton Legion droit répondent toujours, y compris après une veille et quand
  InputPlumber recrée sa manette ; stick bougé en jeu sans réveil de l'isolate
  `evdev-passive-keys` ; retour à l'accueil dès qu'un jeu Steam se ferme ; Wi-Fi
  et Bluetooth à jour dans le menu quand on les change ailleurs.
- [ ] **Volume et luminosité dans le menu rapide** : lus à l'ouverture, pas
  suivis. La luminosité a un uevent (`backlight`) ; `wpctl` n'a pas d'abonnement.
- [ ] **Mesurer le gain mémoire/CPU** face à la session Steam d'origine
  (référence dans `BUGS.md`).
- [ ] **gamescope, reste à voir** : rendu du menu Guide au-dessus d'un jeu en plein
  écran (transparence).
- [ ] **gamescope, fenêtres adoptées** : valider sur la Legion Go qu'une
  AppImage à frontend (Recompia → `pkp`) s'affiche seule au lancement, que le
  Guide puis *Retour* réaffichent le jeu et non le frontend, et que quitter le
  jeu en gardant le frontend ouvert laisse un écran utilisable. Correctif
  validé à la main uniquement (`STEAM_GAME` posé par `xprop`, 21/12/2026).
- [ ] **Catalogue Steam / Flatpak / .desktop** sur la Legion Go : vrais
  `libraryfolders.vdf` et `appmanifest_*.acf` (jeux sur carte SD, outils
  Proton bien écartés), disposition réelle de `appcache/librarycache/`
  (jaquettes portrait, sous-dossiers de hachage), `Exec`/`Icon` des `.desktop`
  Bazzite et des Flatpaks, démarrage à froid de Steam par
  `steam -silent steam://rungameid/<appid>` (délai, pas de fenêtre Big Picture),
  fermeture de Steam après la partie (`close_steam_after_game`).
- [ ] **Steam Big Picture depuis le dock (27/12/2026), jamais essayé avec un vrai
  Steam** : `steam -gamepadui steam://open/bigpicture` à froid et client déjà
  ouvert, fenêtre affichée par gamescope (mise à jour puis Big Picture), jeu
  lancé depuis Big Picture (second Xwayland), menu Guide et retour, fermeture
  par `steam -shutdown` (10 s, puis `SIGTERM`), *Quitter Steam* depuis Steam.
- [ ] **Source Émulation, reste à voir** : pause/reprise par le Guide, Ryujinx
  venu du `PATH` ou de Flatpak, jaquettes au premier scan en ligne.
- [ ] **Batterie système** : mise à jour en direct au branchement/débranchement du chargeur (UPower `DisplayDevice` via D-Bus), sur la Legion Go.
- [ ] Corrélation PID ↔ fenêtre Sway avec RetroArch
  (Wayland/XWayland).
- [ ] Découverte des entrées par `ioctl(EVIOCGBIT)` et hotplug udev.
- [ ] **Barre d'état** : icône réseau vérifiée seulement sur le poste de dev
  (filaire derrière des ponts Docker) ; à voir sur la cible en Wi-Fi (crans
  depuis `/proc/net/wireless`) et câble débranché. Batterie des manettes jamais
  vue sur une vraie manette : xpadneo expose-t-il bien `scope = Device`,
  `capacity` ou `capacity_level`, et un `model_name` lisible ?
- [ ] **Lisibilité sur la TV** : police Nunito, graisses et échelle
  typographique validées seulement en captures headless. Sur la cible, à
  distance de canapé : 100 % suffit-il, et `output * scale 1` (désormais dans
  `deploy/sway/config`) ne gêne-t-il aucune appli lancée ?
- [ ] **Barre d'état sur événements** : netlink vérifié seulement sur le
  poste de dev (création/suppression d'un pont Docker vue en direct). Sur la
  cible : câble débranché/rebranché et association Wi-Fi vus sans délai ?
  xpadneo émet-il un uevent `change` (`udevadm monitor --kernel
  --subsystem-match=power_supply`) à chaque variation de pourcentage, ou
  seulement le sondage de 30 s rattrape-t-il ? Si oui à chaque variation, le
  sondage des batteries peut être allongé ou retiré.
- [ ] **Batterie rattachée à sa manette** : le lien `power_supply` →
  `device/input/input*/event/event*` est vérifié seulement sur un faux arbre
  sysfs. Sur la cible : xpadneo, hid-playstation et hid-nintendo exposent-ils
  bien le même nœud `event*` que `/dev/input/by-id` et `/dev/input` ? Sinon, le
  repli par nom de périphérique prend le relais (à confirmer : `model_name` vs
  nom d'entrée HID).
- [ ] **Sélecteur d'image du profil** : le navigateur en mode image
  (`GameLibraryPort.images`) liste les extensions `.png/.jpg/.jpeg/.webp` sans
  décoder le fichier ; une image corrompue ou un HEIC reste sans erreur mais
  retombe sur l'initiale. À valider sur la cible avec une photo de téléphone et
  un dossier réseau monté (lenteur de listing).
- [ ] **Barre d'état hors Linux** : pas de `NetworkPort` ni de
  `ControllerBatteryPort` pour Windows/macOS, l'icône réseau et les batteries
  y sont absentes (replis `UnsupportedNetwork`/`UnsupportedControllerBattery`).
- [ ] **À propos sur la cible** : `LinuxSystemInfo` lit `/proc/sys/kernel/*`,
  `/etc/os-release` et `/proc/uptime` (vérifié sur un faux arbre) puis
  `df -P -k /` : confirmer que `df` est bien là et que la ligne « libres / total »
  tombe sur le bon système de fichiers (sur une cible avec `/` en overlay ou en
  lecture seule, `df` peut refuser). Vérifier aussi la taille de l'écran
  (pixels physiques de la fenêtre) une fois `output * scale 1` appliqué.
- [ ] **Adresse IP locale** : lue dans `/proc/net/fib_trie` (`/32 host LOCAL`),
  priorisée sur le réseau /24 de la passerelle : sur la cible, vérifier qu'elle
  est bien celle du câble (et non une adresse de pont Docker) et qu'elle suit un
  passage filaire ↔ Wi-Fi.
- [ ] **Connexions** : import, connexion et suppression d'un tunnel WireGuard
  vérifiés sur un vrai NetworkManager 1.42 isolé ; le Wi-Fi seulement sur une
  source factice. Sur la Legion Go : première connexion à un réseau protégé
  (WPA2 et WPA3), mauvais mot de passe puis nouvel essai, oubli, droits polkit
  depuis la session kiosque, tunnel qui laisse vraiment passer le trafic,
  appairage d'un casque Bluetooth.
- [ ] **Borne et relance du Wi-Fi** : sur la Legion Go, le choix de la bande
  marche mais n'évite pas la panne (25/12/2026). *Rester sur cette borne* a tenu
  18 min de stream sans changement de borne ni `bgscan` : vérifier au-delà de
  30 min, et que recharger le pilote ranime la puce MT7922 bloquée
  (`docs/legion_go_runbook.md` § 5 quater) : rapporté par d'autres, pas observé
  ici. Vérifier aussi que détacher un pilote bloqué rend la main, et que la page
  du réseau affiche les vraies valeurs (IP, DNS, vitesse).
- [ ] **Import WireGuard depuis un téléphone** : vérifié avec Chromium sur la
  machine de développement, jamais avec un vrai téléphone ni avec `nmcli`. Sur
  la Legion Go : lecture du QR code à l'écran, page sous iOS et Android, choix
  d'un `.conf` et texte collé, port joignable à travers `firewalld`, adresse
  affichée quand un tunnel ou un pont Docker est monté.
- [ ] **QR code WireGuard existant** : décoder la photo d'un QR code quand le VPN
  ne donne ni fichier ni texte.
- [ ] **À propos hors Linux** : `SystemInfoPort` n'a que son implémentation
  Linux et son repli ; Windows (`GetComputerNameEx`/`GetDiskFreeSpaceEx`) et
  macOS (`sw_vers`, `statfs`) sont à écrire, sinon la page n'y montre que la
  version, l'affichage et l'IP (aucun backend réseau non plus).
- [ ] **Jeux natifs** sous Sway : fenêtre retrouvée par les PID du groupe
  pour un binaire Wayland, un binaire XWayland et un `start.sh` GOG (le script
  reste-t-il parent du jeu, ou la fenêtre appartient-elle à un PID hors du
  groupe ?).
- [ ] **FSR 4 avec `umu-run`** : FSR 4 INT8 réellement actif dans Prey ?
  *Paramètres › Graphismes › Afficher l'indicateur FSR* l'écrit à l'écran.
- [ ] **MAKO** (jamais lancé sur la cible, écrit d'après sa version 5.9.0) :
  Prey démarre par `mako-launch` et sa fenêtre est retrouvée ; ×2 et cible
  120 changent en jeu sans relance ; pause, reprise et fermeture ne laissent
  rien derrière (`mako-vrr-lease` compris) ; la limite d'images compte bien
  les images générées ; *Stats* (mangoapp) reste affiché. Aussi dans Ryujinx
  et dans une application Flatpak (options de `flatpak run` jamais essayées).
- [ ] **Options de lancement Steam** (`steam-run`, jamais essayé avec un vrai
  Steam) : la ligne écrite dans `localconfig.vdf` survit à la synchronisation,
  le jeu démarre et sa fenêtre est retrouvée ; FSR 4 avec GE-Proton. Un jeu
  garde l'option si le launcher est supprimé : prévoir un nettoyage dans
  `deploy/install.sh bazzite-remove`.
- [ ] **lsfg-vk** (multiplicateur seulement) : à ajouter à `kEnhancements` si
  MAKO ne convient pas.
- [ ] **Jeux `.exe` via Wine** (`exe_runner = "wine"`) sous Sway : la fenêtre
  XWayland est-elle bien retrouvée par les PID du groupe (`_NET_WM_PID` posé
  par Wine) ? `SIGSTOP` du groupe gèle-t-il
  proprement le jeu et `wineserver`, et la fermeture (`SIGTERM` puis `SIGKILL`)
  ne laisse-t-elle pas de `wineserver` orphelin qui bloquerait le lancement
  suivant ? Jeux à lanceur (un `.exe` qui en démarre un autre puis quitte) :
  le timeout de démarrage les voit-il comme un échec ?
- [ ] **Jeux sous Windows** : `WindowsGameLibrary` produit l'argv, mais
  `LinuxProcess` lance via `setsid` et les signaux POSIX : le cycle de vie
  n'a pas encore de backend Windows, donc un jeu ne s'y lance pas réellement.
  Les racines (`USERPROFILE`, lettres de lecteur) n'ont pas été vérifiées sur
  une vraie machine.
- [ ] **Jeux sous macOS** : même limite (pas de `setsid` sous macOS, cycle de
  vie Linux seulement) ; de plus `open -W` attend l'application mais n'en est
  pas le parent : la pause `SIGSTOP` et la fermeture n'atteindraient pas le
  jeu. Piste : lancer `Contents/MacOS/<CFBundleExecutable>` lu dans
  `Info.plist`.
- [ ] **Jaquettes macOS** : lecture de l'`.icns` (`CFBundleIconFile`, puis
  `AppIcon.icns`) testée sur des fichiers fabriqués seulement ; les
  `Info.plist` binaires ne sont pas lus (repli sur le premier `.icns`), et les
  applis récentes qui n'ont plus que `Assets.car` resteront sans jaquette.
- [ ] Backends Power **Windows** (`shutdown.exe`/`powrprof`) et **macOS**
  (`pmset`/`osascript`) : écrits depuis la doc des outils, jamais exécutés. À
  vérifier sur une machine réelle avant d'annoncer la parité avec Linux — en
  particulier `SetSuspendState` vs hibernation, et l'autorisation demandée par
  macOS.
- [ ] *Fermer et démarrer* depuis une session conservée : enchaîner
  `closeActive` (reprise `SIGCONT`, terminaison du groupe, libération de
  l'isolation) puis `launch` sur Sway réel, pour une appli locale en pause ; vérifier qu'aucune entrée résiduelle n'arrive à la
  nouvelle application et que les manettes restent utilisables dans la page
  *Manettes* ouverte depuis le dock pendant une session (grab d'isolation
  tenu).
- [ ] **Répétition des flèches maintenues** : à ressentir sur la cible (le
  stick analogique dépend des fronts émis par le backend).
- [ ] **Veille depuis le menu Alimentation sous Sway** : le réveil retrouve-t-il
  la session sans perdre le catalogue ?
- [ ] **Cycle de vie et Guide (bugs corrigés le 22/12/2026)** : sur la console,
  **B** pendant un démarrage, un groupe disparu pendant une transition, le Guide
  pendant l'ouverture du menu rapide, la fermeture depuis le menu rapide, un
  *Retour au launcher* qui échoue et une session finie pendant une opération du
  Guide (cas couverts par `test/lifecycle_controller_test.dart`).
- [ ] **Résolution sous gamescope** : rotation et écran externe
  (`monitors-changed`).
- [ ] **Grille sur un écran très étroit** (une colonne) : non vérifiée.
- [ ] **Vague Legion Go du 23/12/2026** (implémentée, jamais essayée en usage ;
  historique dans `docs/archive/TODO_LEGION_WAVE.md`) :
  - CPU Boost, SMT et nombre de cœurs sous *Avancé* (comportement de
    `CoresEnabled` quand le SMT est coupé).
  - EPP, et son couplage avec le mode Éco Max.
  - Profil secteur / batterie automatique.
  - *Veille automatique* après extinction de l'écran.
  - LEDs RGB des joysticks, vibration (`hid-lenovo-go` et manettes externes).
  - Manette virtuelle `ds5`, au choix et par jeu ; palettes arrière.
  - Batteries L/R des manettes (`switch-launcher-legion-battery`).
  - Choix de la sortie audio (le filtre `Legion GO` doit rester sélectionnable).
  - Mode dock intelligent (écran externe, audio HDMI).
- [ ] **Mesures en jeu** (Prey ou Recompia à 12 et 15 W, avec et sans FSR 4) :
  images/s, temps d'image, watts, mémoire.
- [ ] **Performance sur cible** : allocations et mémoire des images pas encore
  profilées (`docs/audit-performance.md`).

## Architecture

- [ ] **Page *Manettes*, rebuilds** : un vrai changement Bluetooth (connexion,
  batterie, nom, nouvel appareil) reconstruit encore toute la page. Les annonces
  de signal, elles, ne publient plus rien. À reprendre seulement si c'est gênant.
- [ ] **Redémarrage à chaud sur l'embedder** : avec `flutter attach`, **R** ne
  rend pas la main avec l'application entière (probablement des isolates bloqués
  dans `poll`). Le rechargement à chaud (**r**) marche.
- [ ] **Audit des règles, reste à faire** :
  - FFI synchrone sur l'isolate UI : Xlib (`linux_x11_session.dart`), à passer
    dans un isolate et à valider sur la Legion Go.
- [ ] **Deux libérations de la manette en même temps** : le nettoyage d'une fin
  de session peut libérer pendant qu'une libération du Guide est en cours. Avec
  l'entrée evdev, la seconde reçoit `busy` et affiche à tort « manette
  confisquée » (`GuideInputCoordinator.release`). InputPlumber le tolère.
- [ ] **Menu rapide agrandi (150 %)** : vérifier sur la cible que la ligne
  sélectionnée reste visible en dépliant *Avancé* (défilement réécrit,
  `QuickReveal`, sans test dédié pour ce cas).
- [ ] **Page *Manettes* : débit des axes** : pas de limitation à 30 Hz des
  événements `abs` (à ajouter seulement si mesurée utile sur la Legion Go).
- [ ] *(optionnel)* **`AppIdentityHeader`** pour `OverlayMenu` et
  `LaunchNotice` (ancienne tâche `U6`) : examiné, pas extrait, car il n'aurait
  été qu'un habillage sans vraie réduction de code.
- [ ] **Captures** : ajouter un cas 4K, un accueil vide et un branchement de
  manette.

## Environnement de dev Windows

- [ ] **Écran bleu `afunix.sys` pendant les tests** : sous Windows 11 24H2
  (build 26100.9974), `test/sway_ipc_test.dart` faisait planter le noyau
  (`0xD1 DRIVER_IRQL_NOT_LESS_OR_EQUAL`, appel d'un pointeur nul depuis
  `afunix.sys+0xb1fe`, processus `flutter_tester`, 4 fois les 20–21/12/2026).
  Le test est ignoré sous Windows. À réactiver après une mise à jour
  cumulative de Windows qui change `afunix.sys`, en le lançant seul.
  5ᵉ plantage le 21/12 à 08:47 : des worktrees de sous-agents partis
  d'`origin/main`, qui n'avait pas encore la garde. D'où les garde-fous
  (override `IOOverrides` dans `flutter_test_config.dart` + scan statique
  dans `tool/check.dart`, voir README §Tests).
- [ ] **À valider sur la Legion Go après le découpage du cycle de vie** (testé
  sous gamescope avec des faux seulement) : lancement d'un jeu Steam (second
  Xwayland), Guide, retour au jeu, fermeture, réglages d'affichage du menu
  rapide (session X11 désormais sans lecture d'événements).

## Journal (`launcher.log`) — à valider sur la cible

- [ ] Rotation de `launcher.log` à vérifier sur la Legion Go.
- [ ] Les logs de l'isolate evdev (`input_isolate.dart`) et du worker audio ne
  passent pas par le fichier (un isolate n'hérite pas des listeners ; le worker
  audio écrit sur stderr seul) : relayer par message au besoin.

## Menu rapide & InputPlumber (C2) — à valider sur la cible

- [ ] **Manette Xbox 360 posée au démarrage** (`SetTargetDevices xb360
  keyboard mouse`, vérifié à la main le 21/12/2026 : sans Steam, `deck-uhid`
  ne crée aucun nœud et les applis non-Steam, Nightjar ou Ryujinx, n'ont pas
  de manette) : vérifier qu'un jeu Steam ne voit pas deux manettes (la nôtre
  et celle de Steam Input).
- [ ] **Bascule de volume** : lue sur *AT Translated Set 2 keyboard* (déduit
  des capacités evdev, pas encore observé à l'appui) ; à confirmer sur la
  Legion Go, et aucun double pas si InputPlumber l'envoie aussi par D-Bus.
- [ ] **Aucun double événement vers le jeu** : en mode `pass`, Legion L/R ne doivent pas atteindre le jeu ; en mode `always`, rien ne doit fuiter.
- [ ] **Luminosité via logind** : `Session.SetBrightness("backlight", <nom>, n)` sur `/org/freedesktop/login1/session/auto` sans polkit sous Bazzite ; lecture dans `/sys/class/backlight`.
- [ ] **Menu rapide pendant une appli** : la fenêtre Guide s'affiche-t-elle au-dessus du jeu sans lui voler le rendu, et le focus revient-il au jeu à la fermeture (gamescope, étape 4) ?
- [ ] **Binding menu rapide configurable** pour evdev (`NavKey.quickMenu` n'y est jamais émis), et diagnostic *Manettes* (`onInput`) vide sous InputPlumber, apprentissage du bouton Guide indisponible.
- [ ] **Isolation InputPlumber** : `neutralState` et la couverture hotplug sont déclarés vrais (InputPlumber gère la manette composite), à confirmer.
- [ ] **Réglages d'affichage gamescope (Q6), reste à voir** : effet visible de
  chaque filtre (ordre des enums supposé) et sens de la netteté ; mode
  d'agrandissement, `GAMESCOPE_DYNAMIC_REFRESH`, tearing et VRS n'ont pas de ligne
  dans le menu et n'ont jamais été essayés.
- [ ] **Limite *Images/s*, à valider sur la Legion Go** : limite posée par
  `gamescopectl` (essai à la main réussi sur Prey le 22/12/2026, pas encore
  depuis le menu), paliers 30, 48, 60, 72, 144 lus dans les arguments de
  gamescope, retour à la limite du profil par défaut en quittant un jeu.
- [ ] **Fréquence GPU (Q6)** : correction implémentée (rollback `auto` D-Bus sur échec, borne haute jamais réduite en mode `manual`, retry silencieux sur le plancher réel quand `amdgpu` rejette `< 1100 MHz`, `LatestWins`) ; à valider sur la Legion Go.
- [ ] **Fix boucle tactile EV_ABS** : `_axes.configureDevice` et `_emitAxisNav` filtrés sur `_gamepadPaths`, exclusion des mots-clés `touchscreen`/`touchpad`/`stylus`/`mouse` ; à valider sur la Legion Go.
- [ ] **Onglet *Performances* du menu rapide** : `SystemMonitorPort` + `LinuxSystemMonitor` (`/proc/stat`, `/proc/meminfo`, `drm`, `hwmon`) + `BatteryStatus.powerWatts` (`EnergyRate`), polling 1 s uniquement quand l'onglet est affiché ; à valider sur la Legion Go (et régénérer `quick_menu_perf_tab_2560x1600.png`).
- [ ] **Overlay mangoapp, reste à voir** : contenu des niveaux `compact` et
  `detail`.
- [ ] **Profil par jeu, reste à voir** : GPU rendu en `auto`, pas de clignotement à
  la pause/reprise par le Guide. Un échec au lancement n'est pas affiché ; pas de
  profil d'économie d'énergie à l'accueil.
- [ ] **Profil dans le menu rapide, reste à voir** : fréquence GPU, netteté,
  réinitialisation (**X**).
- [ ] **Refonte des menus en jeu, à valider sur la Legion Go**
  (déroulé complet : `docs/legion_go_tests.md`) : lignes
  *Images/s*, *Image* et *Stats* actives sans Steam ; délai d'apparition du TDP
  après le passage en *Perso* (2 s au plus) ; sens de la netteté ; profil encore
  en place après un aller-retour par le menu Guide ; *Changer de jeu* (fermeture
  puis lancement) ; passage direct entre les deux menus sans clignotement ;
  veille depuis le menu Guide puis réveil ; **Y** reçu pendant un démarrage
  Steam ; tactile sur les tuiles et les segments.
- [ ] **Alerte de batterie au-dessus d'un jeu, à valider** : visible sous
  gamescope sans prendre le focus, et sous Sway ; pilotes de manette qui
  n'émettent pas d'uevent quand la charge baisse (pas d'alerte avant le retour au launcher).
- [ ] **Netteté déjà enregistrée** : une valeur écrite dans `perf_profiles.json`
  avant l'inversion se lit à l'envers ; pas de migration, la régler à nouveau.
- [ ] **Pavé tactile à faire fonctionner** : constaté le 22/12/2026 par Thomas,
  il ne marche ni dans KDE ni dans les autres applications. InputPlumber le lit
  (`hidraw1`) et expose une souris virtuelle ; chercher où les mouvements se
  perdent (profil InputPlumber, cible `touchpad` absente de nos
  `targetDevices`, `InterceptMode`).
- [ ] **Émulation DualShock / DualSense** : la manette virtuelle Xbox 360 n'a ni
  gyroscope ni pavé tactile. Essayer une cible InputPlumber qui en a (`ds5`…),
  au choix ou par jeu, et revalider boutons, vibrations, Guide + A du bouton
  Legion droit et Ryujinx (`motion_backend`). D'ici là, la tuile *Gyroscope*
  n'a pas d'effet en jeu.
- [ ] **Tuiles *Pavé tactile* et *Gyroscope*, à valider sur la Legion Go** :
  bascule réelle, choix remis après une veille et après un redémarrage
  d'InputPlumber.
- [ ] **Lot du 22/12/2026, à valider sur la Legion Go** :
  - InputPlumber redémarré à l'accueil, en jeu et menu Guide ouvert :
    `InterceptMode` 2 / 1 / 2, manette `xb360`, bouton Legion droit, tuiles pavé
    et gyroscope, ligne « controller restored » au journal. En cas d'échec :
    `steamosctl switch-to-game-mode`.
  - Extinction de l'écran : atténuation puis extinction à l'accueil, réveil par
    stick, A, volume, power et tactile sans action, veille puis réveil écran
    allumé, jamais pendant un jeu, écran externe, arrêt du launcher écran éteint.
  - Fermeture de Steam : client reconnu sous Bazzite, pas de fenêtre parasite,
    deux jeux Steam enchaînés avant et après 5 s.
  - Temps de jeu : veille en pleine partie non comptée, `play_time.json` écrit
    quand la session s'arrête en jeu.
  - Doublon Ryujinx : aucune tuile Ryujinx dans *Applications* (sinon noter
    l'`Exec` ; AppImage et Flatpak Ryubing ne sont pas reconnus).
- [ ] **Limite de charge, à valider sur la Legion Go** : ligne de *Paramètres ›
  Affichage* depuis la session de jeu (le backend seul y a été essayé le
  22/12/2026), charge jusqu'à 100 % une fois coupée, choix gardé après un
  redémarrage.
- [ ] **Temps de jeu après un crash du launcher** : l'application dégelée n'est
  pas réadoptée, son temps n'est plus compté.
- [ ] **À essayer avant de l'ajouter aux menus** : VRS, capture d'écran
  (gamescope), définition de rendu par jeu (FSR ne sert que si le jeu tourne
  sous la définition de l'écran).
- [ ] **Lot du 23/12/2026 (Manettes, Bluetooth, Batterie & Accueil), à valider sur la Legion Go** :
  - Profil YAML InputPlumber (`QuickAccess -> dbus: ui_quick`, `Guide -> dbus: ui_guide`) : 0 événement `BTN_SOUTH`/`BTN_MODE` reçu sur `Microsoft X-Box 360 pad` en jeu lors de l'appui sur Legion gauche ou droit.
  - Centre *Manettes & Bluetooth* : activation Bluetooth, scan BlueZ (30 s), appairage + `Trusted=true` + connexion d'une manette Bluetooth réelle, navigation dans le launcher + isolation (`EVIOCGRAB`) via `HybridInputService` sans double-input avec la manette intégrée.
  - Alerte batterie faible (5–25 % par pas de 5 %) et mode **Éco Max automatique** en jeu (plafond TDP / FPS / 60 Hz sans modifier le profil sauvegardé, hystérésis +3 %, restauration sur secteur, override manuel depuis le menu rapide).
  - *Filtres sur l'accueil* (`home_filters = false` par défaut → rangée unifiée *Tout*, bascule dans *Paramètres › Accueil › Grille*).
- [ ] **Legion R pendant une appli** : nom du nœud de la manette virtuelle, et
  effet du Guide + A reçu par le jeu.
- [ ] **Menu rapide, latence d'ouverture** : entre l'appui sur Legion R et
  l'affichage. Si elle gêne, préchauffer les clients D-Bus et la vue Guide au
  repos (jamais fait), en vérifiant que la vue cachée ne coûte rien au GPU.
- [ ] **Menu rapide, coût du panneau en jeu** (ancienne tâche `Q4`) : les
  abonnements par ligne et le contour fixe sont faits. Restent l'ombre floue du
  panneau latéral (`sidePanel`) et la fenêtre plein écran de `guide_window.cc`
  pour un panneau qui n'occupe que le bord droit (le menu Guide et les modales
  centrées ont besoin du plein écran).
- [ ] **Packaging et mise à jour côte à côte, à valider sur la Legion Go** :
  migration de l'installation à plat par `install.sh --session bazzite` (et
  depuis un dossier mis à jour par l'ancien launcher), mise à jour réelle entre
  deux releases, redémarrage après mise à jour, watchdog sur une version
  bloquée, retour arrière, `--battery`, `deploy_legion.sh`.
- [ ] **Même chose sur le PC Debian (Sway)** : `install.sh binary`/`user`,
  service avec `KillMode=mixed` (jeux lancés par le launcher, portée cgroup),
  mise à jour et retour arrière sous `systemctl --user`, suppression de
  `/opt/switch_launcher`.
- [x] **Releases** : v0.1.0 signée et publiée par `tool/release.dart`
  (25/12/2026), avant tout essai de cette version sur une machine cible.
- [ ] **Mise à jour signée** : jamais essayée de bout en bout (il faut une
  version suivante) ; sauvegarder la clé `~/.ssh/switch_launcher_release`.
