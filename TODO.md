# TODO

Points relevés lors de la refonte visuelle et sonore (commit `8a49f19`), à
traiter plus tard. Les éléments marqués *roadmap* reprennent la section
« État & roadmap » du README sans revérification dans le code.

## Fonctionnalités manquantes

Relevé du 2026-12-21 (retours sur la Legion Go) :

- [x] **Répétition des flèches maintenues** : une direction maintenue renvoie
  l'input en continu (délai initial puis cadence) au lieu d'obliger à
  marteler. Uniquement dans le launcher, jamais vers le jeu. Fait :
  `KeyRepeater` (400 ms puis 90 ms), testé en temps virtuel ; à ressentir sur
  la cible (stick analogique : dépend des fronts émis par le backend).
- [x] **Menu rapide : connectivité** : gérer facilement Bluetooth, Wi-Fi, mode
  avion, etc. depuis le panneau de droite (nouveau port système par capacité,
  cf. AGENTS.md § Portabilité). Fait : `ConnectivityPort` + `LinuxConnectivity`
  (`nmcli radio wifi`, `rfkill`), lignes Wi-Fi / Bluetooth / mode avion dans
  l'onglet *Rapide*. Autres radios (NFC, GPS…) non traitées.
- [x] **Menu rapide : onglet courant plus lisible** : distinguer nettement
  l'onglet actif (atténuer les autres par opacité, ou autre marqueur). Fait :
  barre à l'accent sous l'onglet courant, autres à 40 % d'opacité (thème
  `ModalStyle` / `LauncherSurfaces`).
- [x] **Alignement des cartes sur la barre d'état** : en rangée comme en grille,
  le bord gauche de la première carte (et le bord droit en grille) s'aligne
  sur le contenu des barres haute et basse, au lieu du retrait propre au
  contenu (`rowStart` ≠ `safeInset`). Fait : `rowStart = safeInset`. Effet de
  bord : plus de place, donc 5 tuiles de rangée entières à 1080p et des tuiles
  de grille un peu plus grandes que celles de la rangée.
- [x] **Grille : retirer le titre de dossier** (« Tous les logiciels », nom du
  dossier) dans la barre haute : doublon du fil d'Ariane du pied de page.
  Fait : `_FolderHeading`, le paramètre `heading` de la barre d'état et le
  style `folderHeading` sont supprimés.
- [x] **Paramètres : options alignées en haut** : la `Row` sidebar / contenu
  de `SettingsPage` est étirée (`CrossAxisAlignment.stretch`) : le panneau
  prend toute la hauteur et une catégorie courte commence en haut.
- [x] **Indicateur volume / luminosité (OSD)** : `levelOsdProvider`
  (`shared/notifications/`) alimenté par `QuickSettingsNotifier.adjust`,
  masqué 1,5 s après le dernier changement ; `LevelOsdLayer` en haut à gauche
  (surface du toast + barre de niveau du menu rapide). Pas affiché quand le
  menu rapide, qui montre déjà la valeur, est ouvert. À valider sur la cible :
  visible seulement quand la fenêtre du launcher est affichée (pas par-dessus
  un jeu en cours).
- [ ] **Échelle d'écran par jeu / appli** : changer l'échelle (scale /
  résolution de rendu gamescope) au lancement d'un jeu ou d'une appli, et la
  rétablir au retour au launcher (réglage par application, comme le profil de
  performance).
- [x] **Menu rapide / profil de performance : bascule CPU Boost, SMT et cœurs
  CPU** : ajoutés sous *Avancé* dans le menu rapide (`QuickRow.cpuBoost`,
  `QuickRow.smt`, `QuickRow.cpuCores`), enregistrés par jeu et globalement
  (`GamePerfProfile`), appliqués via `steamos-manager` (`CpuBoost1`) et
  `PowerStation` (`org.shadowblip.CPU`), avec bulle d'aide (`+` / `-`,
  `HelpBubblePanel`). À valider sur la cible (notamment le comportement de
  `CoresEnabled` quand le SMT est coupé). Note : `CpuScheduler` (`lavd`) sur
  `SteamOSManager1` lance `scx_loader.service`, mais sans
  `/etc/scx_loader/config.toml` aucun ordonnanceur `sched_ext` n'est activé.
- [x] **Grille : marge sous la dernière rangée** : la zone de la grille garde
  la même marge que la rangée au-dessus du pied de page et n'affiche que des
  rangées entières (`gridViewportHeight`) ; une rangée de plus quand il suffit
  de réduire les tuiles de 15 % au plus (`_minGridShrink`), les colonnes
  restant calées bord à bord par un espacement horizontal élargi
  (`gridColumnGap`).
- [x] **Menu rapide : glyphe du rappel *Ajuster*** : `◀ ▶` (absent de la
  police, carrés vides) remplacé par `ControllerButtonGlyph.leftRight`, comme
  dans les Paramètres.

- [x] **Catalogue Steam / Flatpak / .desktop** (plan Legion Go, étape 7) :
  `AppSourcePort`, `SteamLibrary`, `FlatpakApps`, `DesktopEntries`, réglages
  `source_*`, ids `steam:`/`flatpak:`/`desktop:`, lancement Steam à la demande
  (`steam -silent steam://rungameid/<appid>`, `steamAppId` dans le spec).
- [x] **`close_steam_after_game` appliqué** : `steam -shutdown` 5 s après la fin
  du jeu, seulement si le launcher a démarré le client (`SteamGameLauncher`).
- [ ] **Jeu Steam suivi par son reaper, à valider sur la cible** : lancement
  pendant une mise à jour du client, pause/reprise (SIGSTOP de l'arbre du
  reaper, Steam intact), fermeture depuis le Guide, retour à l'accueil quand
  on quitte le jeu, fenêtre trouvée par PID de l'arbre (Proton). `ProcessPort.launch(isCancelled:)` permet d'annuler l'attente du jeu (3 min
  max), branché sur `_disposed` dans `AppController`. Refus quand
  le Steam de KDE tourne (gamescope imbriqué en mode Bureau).
- [x] **Clavier virtuel à la manette** branché sur les lignes des Paramètres
  (nom du profil, textes d'une application ajoutée).
- [ ] **Clavier virtuel, à valider sur la cible** : lisibilité à 150 % sur la
  Legion Go, saisie AltGr et touches mortes (^ puis e) d'un clavier physique,
  qui ne passent pas par la composition de texte du système.
- [x] **Jaquette dont le chemin contient des espaces** : `MenuEntry.artwork`
  construit l'URI depuis un chemin (`Uri.file`) et `AppArtwork.resolve` le
  relit tel quel ; espaces, `#` et `%` compris (`test/app_cards_test.dart`)
- [x] **Type de fenêtre sans effet** : `EntryType` et la clé `type` retirés ;
  une ancienne `config.toml` qui la contient se charge toujours.
- [x] **Couches : `AllSoftwareFolder` dans la couche application** : le
  modèle `focus_state.dart` importe `catalog_order.dart` pour le tester ;
  déplacer `AllSoftwareFolder` dans les modèles du catalogue.
- [x] **Libellé du filtre construit dans la vue** : `‹ nom · N ›` est assemblé
  dans un `select` de `home_container.dart` ; le porter par un helper
  d'`AppStrings`.
- [x] **Titres non traduits** : dossiers de `catalog_organizer.dart`
  (« Applications », « Emulation ») et sources « Steam »/« Flatpak » de
  `options_menu.dart` contournent `strings.text`.
- [x] **`appSourceEnabled` ignore un kind inconnu** (`_ => false`) en silence
  (`app_sources_provider.dart`).
- [x] **Doublon Ryujinx** : ses entrées Flatpak et `.desktop` sont masquées tant
  que la source *Émulation* liste des jeux (`withoutEmulatorLaunchers`).
- [x] **Retrait d'une application manuelle** : son id reste dans
  `favorite_entries`/`hidden_entries` (`SettingsActions.removeApplication`),
  contrairement à `removeFromList`. Le premier correctif comparait l'id nu à
  des ids `local:<id>` et ne nettoyait rien ; corrigé, avec un test « masquer,
  retirer, rajouter ».
- [x] **Message de `GameLibraryException`** à l'ajout d'une application : traduit,
  avec un test.
- [ ] **Erreurs d'ajout hors `GameLibraryException`** (`FileSystemException`…) :
  affichées brutes.
- [x] **`manualEntry` lit le `.desktop` par `File`** direct, sans lecture
  injectable (`manual_application.dart`).
- [x] **Panneau `FilePanel*` (ex-`GameFoldersPanel*`)** : renommé, le panneau sert aussi à l'image
  de profil et aux applications.
- [x] **Liste des pastilles du dock dupliquée** : `kDefaultDock`
  (`dock_action.dart`) et la liste littérale de `dockProvider`
  (`focus_provider.dart`).
- [x] **Second A pendant un démarrage** : ignoré, dans le journal seulement.
- [x] **Fermeture des ressources du compositeur dupliquée** dans
  `compositor_providers.dart` (`closeResources` et le `catch`).
- [x] **Échec d'ouverture du second Xwayland silencieux** : journalisé
  (`[gamescope]`, `launcher.log`) ; aucun message à l'écran, les jeux Steam
  resteraient introuvables sans toast.
- [x] **Messages d'échec du cycle de vie** : typés (`LifecycleError`), une phrase
  courte par cas, le détail dans le journal.

- [x] **Batterie dans la barre d'état** : `BatteryPort`, `LinuxBattery` (UPower), réglage `show_battery`.

- [x] **Pastille « Power » du dock** : menu modal *Veille / Redémarrer /
  Éteindre* (`features/power/`), routé par `PowerMenuInput`
  (`app/shell/input/modal_input.dart`), B annule ; les actions passent par
  `PowerPort` (`systemctl suspend|reboot|
  poweroff`, refus remonté en toast). Reste à valider sur la cible : la veille
  réveille-t-elle bien la session Sway sans perdre le catalogue ?
- [x] **X sur l'accueil** : menu modal *Options* (`features/options/`) sur la
  tuile sélectionnée, routé par `OptionsMenuInput` et monté dans
  l'accueil. `Informations` (source, type, profil, commande, identifiant) est un
  panneau en lecture seule dans le même panneau, `B` revient à la liste.
  `Retirer de la liste` écrit l'id du nœud dans `hidden_entries`
  (`SettingsActions.removeFromList`) et le catalogue le filtre, dossiers et
  compteurs recalculés. `Fermer le logiciel` (`AppController.closeActive`)
  n'apparaît que si la tuile est l'application en cours, session conservée
  comprise. Reste ouvert : les tuiles dossier n'ont pas d'options (`X` y sonne la
  butée) ; les dossiers restent retirables via leur propre tuile.
- [x] **Y sur l'accueil — favoris** : **Y** épingle la tuile sélectionnée dans
  une rangée *Favoris* placée en tête de liste, juste après *Tout* (absente quand elle est vide),
  dans l'ordre d'ajout, avec une étoile sur la vignette. État persisté dans
  `favorite_entries` (`SettingsActions.toggleFavorite`), catalogue filtré par
  `_favorites` (ids périmés ignorés) ; le curseur reste sur sa section grâce au
  suivi par nom dans `FocusNotifier._updateSections`. Sur le dock ou un dossier,
  **Y** sonne la butée ; *Retirer de la liste* (X) détache aussi la tuile des
  favoris. La rangée suit le dernier lancement (voir *Ordre des tuiles*).
- [x] **Dossiers de jeux** : *Paramètres › Bibliothèque* choisit des dossiers à la
  manette (navigateur depuis le dossier personnel, les disques montés et `/`),
  les sous-dossiers sont scannés et chaque jeu devient une tuile (rangée
  *Jeux* ou dossier *Jeux PC*), derrière `GameLibraryPort` : binaire ELF ou
  script `#!` exécutable sous Linux (`.exe` via `exe_runner`, vide par
  défaut), `.exe` sous Windows, bundle `.app` sous macOS. Jaquettes : image
  `cover`/`poster`/`boxart`/`folder`/nom du jeu/`icon` dans le dossier du jeu,
  sinon `support/icon.png` (GOG) ou `UnityPlayer.png` (Unity) sous Linux,
  `.icns` du bundle sous macOS, en octets par `GameLibraryPort.artwork` et
  mises en cache par contenu (`games_provider.dart`). Reste ouvert : pas
  d'icône extraite d'un `.exe` (ressources PE → ICO, sous Windows et via Wine),
  ni de l'intérieur d'une `.AppImage` ; pas de `WINEPREFIX` par jeu (passer par un script en
  `exe_runner`), pas de rescan automatique quand un disque est branché
  (*Analyser à nouveau*). Les jeux à plusieurs exécutables (Unreal :
  `Jeu.sh` + `Jeu-Linux-Shipping`) donnent plusieurs tuiles, à masquer avec X.
- [ ] **Fond vidéo** (M7, *roadmap*).
- [x] **Image de profil** : initiale colorée ou image choisie (*Paramètres ›
  Profil*).
- [ ] **Plusieurs utilisateurs** : un seul profil aujourd'hui.
- [x] **Ordre des tuiles** : historique de lancement
  (`features/catalog/application/launch_history.dart`, fichier d'état
  `$XDG_STATE_HOME/switch-launcher/history.json`, enregistré par le shell au
  passage en `running`) ; rangées, dossiers et favoris triés par dernier
  lancement (`catalog_order.dart`) ; rangée coupée à `home_row_limit` (12 par
  défaut, 6 à 100, réglée aux flèches dans Paramètres) + tuile *Tous les
  logiciels* (tout le catalogue en grille), classée par dernier lancement et
  filtrée avec L/R dans la grille (Tout, Jeux, Steam, Émulation, Jeux PC,
  Applications, Mes ajouts ; `library_filter.dart`) ; réglage
  *Ordre des tuiles* (`home_order`) pour garder l'ordre de la config.

- [x] **Rangée *Tout* par défaut** : `sectionsProvider` place en tête une
  rangée avec toutes les applications (≥ 2 rangées, hors mode dossiers), au
  lieu de démarrer sur la première catégorie.
- [x] **Grille : format d'image respecté** : `fitGrid` réduisait la hauteur
  relative (largeur étirée, hauteur fixe), rognant les jaquettes ; les tuiles
  rétrécissent désormais à ratio constant.
- [x] **Couleur d'accent blanche** dans les choix prédéfinis.
- [x] **Accueil plus aéré** : tuiles de rangée réduites (384 → 320 px de
  référence), titre sélectionné sur 2 lignes au plus, borné à la largeur de la
  carte et décollé de 20 px ; grille à `grid_columns` colonnes (5 par défaut,
  réglable dans *Paramètres › Accueil*).

## Partiellement faits / incohérences

- [x] **Goldens périmés** : relus et régénérés le 2026-12-21 (Paramètres,
  Manettes, accueil) ; `flutter test test/screenshot_test.dart` repasse.

- [x] **Menu Power et session conservée** : la ligne *Alimentation* du menu
  Guide ouvre le menu Power au-dessus de l’overlay (`OverlayChoice.power`),
  y compris pendant une session conservée ; **B** referme
  le menu et rend la main au menu Guide. Règle de modalité unifiée : le dernier
  ouvert gagne, ouvrir le Guide referme le menu Power. Depuis, Power, Options
  et « Fermer le logiciel ? » partagent un emplacement unique
  (`shared/modal/modal_provider.dart`) : la règle tient par construction.
- [x] **Session conservée** : l'appli suspendue s'affiche comme première tuile
  (déplacée, pas dupliquée) avec une pastille *En pause* ; le
  bandeau `SessionResumeBanner` est supprimé. `retainedSessionProvider` alimente
  `FocusState.session` (voir l'entrée suivante).
- [x] **Session conservée — navigation libre** : la session entre dans le
  `FocusState` (`session`, en tête de la rangée racine de chaque section) ;
  l'accueil reste navigable, dock et favoris compris. **A** sur la session la
  reprend ; **A** sur une autre appli ouvre *Fermer le logiciel ?*
  (`features/session_switch/`, *Annuler* par défaut) ; *Fermer et démarrer*
  appelle `closeActive` puis `launch`, et ne lance rien si la session est
  toujours là (toast).
- [x] **Tuile sans jaquette, titre long + badge** : sur le placeholder généré,
  le titre remonte au-dessus du badge au lieu de passer dessous (test dans
  `folder_tile_test.dart`, golden `home_retained_session_1920x1080.png`).
- [x] **Session conservée** : la barre du bas affiche « Ⓐ Reprendre » (ou
  « Retour au stream ») quand A reprend la session.
- [x] **Clés de config mortes** : `icon_size`, `columns`, `selected_icon`
  supprimées.
- [x] **Version « À propos »** : constante `kAppVersion`
  (`lib/src/app/app_version.dart`), alignée sur le pubspec par
  `test/app_version_test.dart`.
- [x] **Toasts non traduits** : passés par `AppStrings` (`labelled`). Restent
  en anglais les messages dynamiques venant d'ailleurs (avertissement Sway,
  erreurs du cycle de vie).
- [x] **Dossiers — pastille de comptage** : le compteur n’est plus une pastille
  posée sur la vignette en bas à droite (elle masquait le quatrième artwork et
  sa légende). La quatrième cellule de l’aperçu 2×2 porte le nombre, l’aperçu
  affiche donc au plus trois artworks ; sans artwork, le compteur passe sous le
  pictogramme dossier.
- [x] **Dossiers — ouverture** : un dossier ouvert affiche une **grille** de
  deux rangées de tuiles plus petites (`features/home/presentation/widgets/
  tile_grid.dart`, tuile partagée dans `catalog_tile.dart`), ancrée à gauche
  comme la rangée et défilant par rangées (`_firstRow`) quand le dossier dépasse
  deux rangées. `↑`/`↓` déplacent d'une rangée (`FocusState.tilesPerRow`,
  publié par `_FocusedTiles` après la frame) et ne rejoignent le dock qu'à la
  dernière rangée. Le pied de page affiche le fil d'Ariane
  (`Accueil › PC local`) via `FocusState.breadcrumb`. Restent ouverts : les
  dossiers imbriqués (un seul niveau aujourd'hui) et le rendu d'une grille sur
  un écran très étroit (une colonne, non vérifié sur la cible).
- [x] **Menu Guide à cinq entrées** : les rappels *B/A* sont passés dans le
  panneau, sous une ligne de séparation, donc ils ne croisent plus les
  pastilles du dock dans la composition de repli (sans `gtk-layer-shell`).
  Voir `overlay_1920x1080.png`.

- [x] **Cycle de vie : quatre bugs (22/12/2026)** : **B** pendant un démarrage
  ferme l'application ; un groupe disparu pendant une transition ne reste plus
  « en cours » ; Guide pendant l'ouverture du menu rapide ne prend la manette
  qu'une fois ; fermer depuis le menu rapide cache sa fenêtre ; un Guide qui
  échoue par-dessus le menu rapide cache sa fenêtre avant de rendre la manette.
  Un test par cas dans `test/lifecycle_controller_test.dart`. À valider sur la
  cible.

## Sons

- [ ] **Écoute sur la cible** : sons vérifiés techniquement seulement
  (fréquences, durées), jamais écoutés. Ajuster dans
  `lib/src/features/audio/application/sound_synth.dart` ; audition via
  `dart run tool/play_sounds.dart`.
- [x] **Volume dans les Paramètres** : ligne « Volume » (5 % → 100 %, pas de
  5 %) dans *Paramètres › Audio*.
- [x] **Choix de la sortie ALSA** : clé `sound_device`, lue au démarrage.
- [ ] **Son de démarrage** : absent.
- [ ] **HDMI** : la coupure du premier son n'est qu'atténuée (2,5 s de
  silence entretenu après chaque son). Le premier son après un long repos peut
  être tronqué sur certaines TV ; à mesurer sur la cible.
- Windows : aucun son, choix volontaire. Le port `SoundOutputPort` est en
  place : un backend Windows serait un `windows_sound_output.dart` plus une
  branche dans `platformSoundOutput()`.
- [ ] **Sortie audio après passage au port** : le chemin ALSA est inchangé,
  mais le worker ouvre désormais la sortie *avant* de synthétiser les sons.
  Vérifier sur la cible que les sons démarrent toujours au boot, et qu'une
  sortie HDMI débranchée puis rebranchée est bien rouverte.

## À valider sur la cible (*roadmap*)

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
- [ ] **Surimpression Wayland des menus en jeu** (`docs/guide-window.md`) :
  validée sur Nightjar le 22/12/2026 (menu rapide et menu Guide au-dessus du
  jeu). Reste à vérifier : le toucher, les avis de batterie, un jeu Steam, et
  Recompia à 15 W (avant : raster p95 37 à 92 ms, 15 à 30 images/s).
- [ ] **Activer la surimpression par défaut** : `SWITCH_LAUNCHER_WAYLAND_OVERLAY`
  n'est posée qu'à la main dans le fichier de session de la console ;
  `deploy/install.sh bazzite` l'écraserait. Rendre aussi `libgtk-layer-shell-dev`
  obligatoire au build : sans elle, l'option est ignorée sans erreur de
  compilation.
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

- [x] **Rechargement à chaud de `config.toml`** : vu sur la Legion Go après une
  modification en SSH (journal du 21/12/2026, « config reloaded »).
- [ ] **Rechargement à chaud, reste à voir** : le toast *Configuration rechargée*
  et une entrée modifiée (`args`) prise au lancement suivant.
- [ ] **Second Xwayland (`STEAM_MULTIPLE_XWAYLANDS=1`)** : le launcher ouvre
  `:N+1` en plus de `$DISPLAY` pour retrouver les jeux Steam (sinon bloqué sur
  « Démarrage… »). À valider sur la cible avec `--xwayland-count 2` : le jeu
  est trouvé, passe en base layer, et la reprise/fermeture fonctionnent.

- [x] **Premier essai sur la Legion Go (21/12/2026)** : build Debian 12
  (glibc ≤ 2.34) lancé à la main dans la session gamescope. Le runner compile
  (mode gamescope du Guide sans gtk-layer-shell), GTK part bien en X11 et
  InputPlumber passe en mode 2. Deux bugs corrigés : le launcher ne se
  présentait jamais au démarrage (`AppController.presentLauncher`, réessayé
  jusqu'à ce que sa fenêtre existe) et un `kill` laissait InputPlumber en
  mode 2, manette capturée (`termination_providers.dart` : arrêt propre sur
  SIGTERM/SIGINT/SIGHUP — systemd envoie aussi SIGHUP en fermant une session,
  `KillUserProcesses=true` sur Bazzite). Le focus gamescope est **validé** :
  `Window focus changed … to: 58720259` (fenêtre du launcher) dans le journal
  de la session. SIGTERM vérifié : mode d'interception rendu (2 → 0). Limite
  connue : si gamescope meurt d'abord, `gamescopereaper` tue le launcher sans
  arrêt propre.
- [x] **Veille sous KDE (21/12/2026)** : lancé dans un gamescope imbriqué
  depuis le Bureau, l'écran s'éteignait après 60 s alors qu'on naviguait
  (manette invisible pour KDE). Corrigé par `ScreenIdlePort` (inhibition
  `org.freedesktop.ScreenSaver` tenue 60 s après le dernier appui) ;
  `SimulateUserActivity` essayé d'abord : ignoré par KDE Wayland. Vérifié :
  l'inhibition est bien tenue, mais elle ne rallume pas un écran déjà
  éteint (à traiter avec la veille de la session dédiée).
- [x] **Résolution sous gamescope (21/12/2026)** : le launcher restait en
  1280×720 (16:9 avec bandes noires) ; `screen_fit.cc` le met à 2560×1600,
  vérifié dans le gamescope imbriqué. À valider : rotation/écran externe
  (`monitors-changed`).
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
  bureau. Bascule vers le Bureau validée (21/12/2026). Pas de confirmation
  avant la bascule : une session en pause est perdue. La sortie de session
  tue le launcher par SIGKILL (pas d'arrêt propre possible).
- [ ] **Plantage X11 au lancement d'un jeu Steam** : gestionnaire d'erreurs
  Xlib appelé depuis l'isolate d'événements. Corrigé (`NativeCallable.listener`
  appelable de tout thread), **à valider sur la cible** en lançant un jeu Steam
  dans la session dédiée. Relevé le 21/12/2026 : launcher redémarré vers 19:19:49,
  18 s après un premier lancement de SpeedRunners (cause non établie) ; au second
  lancement, erreur X11 journalisée sans plantage et jeu suivi. À la fermeture,
  `SIGCONT NOT delivered to tree` (l'arbre s'est arrêté quand même).
- [x] **Un cgroup par application** : pause par `cgroup.freeze`, arrêt complet
  par `cgroup.kill`, repli sur les signaux (`AppCgroups`). Vérifié sur le poste
  de dev avec systemd 252 et de vrais processus : pause, reprise par un autre
  launcher, démon récalcitrant tué, jeu gelé emporté par la fin de la session.
- [ ] **Cgroup, à valider sur la Legion Go** : jeu Steam/Proton déplacé depuis
  le cgroup de Steam (pause, reprise avec le son, fermeture, Steam intact),
  jeu Flatpak gelé dans le scope de Flatpak (non essayé, Flatpak absent du
  poste de dev), veille avec un jeu en pause, passage au Bureau avec un jeu en
  pause. Commandes dans `docs/legion_go_runbook.md` § *Cgroup d'un jeu*.
- [x] **Consommation du jeu dans le menu rapide** : processeur et mémoire lus
  dans son cgroup (`CgroupUsage`).
- [ ] **Consommation, à valider sur la Legion Go** : contrôleur `memory` actif
  sur Bazzite, chiffres cohérents avec `systemd-cgtop --user`
  (`docs/legion_go_tests.md` § 10).
- [ ] **CPU au repos** : ~57 % d'un cœur à l'accueil, causé par la pulsation
  infinie du cadre de focus. Pulsation bornée à ~5 s après chaque arrivée du
  focus, **à mesurer sur la cible** (`top`, accueil sans entrée).
- [x] **Réveils au repos** : isolates d'entrée et X11, fin des processus et
  radios passés du sondage aux événements du noyau. Accueil au repos sous un
  Sway headless, build release, backend evdev, 20 s : 39,8 réveils/s avant,
  0,1 après.
- [ ] **Réveils au repos, à valider sur la Legion Go** : volume, bouton power et
  bouton Legion droit répondent toujours, y compris après une veille et quand
  InputPlumber recrée sa manette ; stick bougé en jeu sans réveil de l'isolate
  `evdev-passive-keys` ; retour à l'accueil dès qu'un jeu Steam se ferme ; Wi-Fi
  et Bluetooth à jour dans le menu quand on les change ailleurs.
- [ ] **Volume et luminosité dans le menu rapide** : lus à l'ouverture, pas
  suivis. La luminosité a un uevent (`backlight`) ; `wpctl` n'a pas d'abonnement.
- [ ] **Mesurer le gain mémoire/CPU** face à la session Steam d'origine
  (référence dans `BUGS.md`).
- [x] **Écran au repos dans la session gamescope dédiée** : atténué puis éteint
  par le launcher (`ScreenBlanker`, `screen_off_minutes`).
- [x] **gamescope (Legion Go, plan C1)** : focus d'un jeu non-Steam, session X11
  (`GDK_BACKEND=x11`), runner compilé, menu Guide ouvert avec isolation des
  entrées (journaux des 21 et 22/12/2026).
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

- [x] **Source Émulation (Switch)** sur la Legion Go : jeux lancés par
  `Ryujinx.sh`, fenêtre retrouvée, retour à l'accueil (21 et 22/12/2026).
- [ ] **Source Émulation, reste à voir** : pause/reprise par le Guide, Ryujinx
  venu du `PATH` ou de Flatpak, jaquettes au premier scan en ligne.

- [ ] **Batterie système** : mise à jour en direct au branchement/débranchement du chargeur (UPower `DisplayDevice` via D-Bus), sur la Legion Go.

- [ ] Corrélation PID ↔ fenêtre Sway avec RetroArch
  (Wayland/XWayland).
- [ ] Overlay `gtk-layer-shell` au-dessus d'un plein écran sous Sway, sans
  changement de workspace (sur le poste de dev la bibliothèque est absente :
  build en repli mono-fenêtre).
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
  passage filaire ↔ Wi-Fi. Le SSID reste à faire (catégorie *Réseau*).
- [ ] **À propos hors Linux** : `SystemInfoPort` n'a que son implémentation
  Linux et son repli ; Windows (`GetComputerNameEx`/`GetDiskFreeSpaceEx`) et
  macOS (`sw_vers`, `statfs`) sont à écrire, sinon la page n'y montre que la
  version, l'affichage et l'IP (aucun backend réseau non plus).
- [ ] **Jeux natifs** sous Sway : fenêtre retrouvée par les PID du groupe
  pour un binaire Wayland, un binaire XWayland et un `start.sh` GOG (le script
  reste-t-il parent du jeu, ou la fenêtre appartient-elle à un PID hors du
  groupe ?).
- [x] **Prey ajouté à la main** : démarre sur la Legion Go (22/12/2026, fenêtre
  du jeu en 5 s environ après celles de Wine).
- [x] **`umu-run` sur la Legion Go** : Prey démarre, fenêtre retrouvée sous
  gamescope (22/12/2026).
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

## Architecture

- [x] **Audit des règles d'`AGENTS.md` (22/12/2026)** : `config.toml` invalide
  au démarrage (valeurs par défaut, copie `config.toml.invalid`), TDP et
  fréquence GPU d'un profil enregistré ramenés dans la plage de la machine.
  Écarts légers corrigés ensuite : `ref.mounted` après les `await`, plus de
  `catch (_) {}` vide, échecs d'écriture journalisés, `StoreException` à la
  sortie des stores, `CommandPower` et `FileSystemGameLibrary` sortis de leurs
  contrats, chemins en `package:path` et dossier d'état calculé à un seul
  endroit, `==` sur `PerfProfiles` et `LauncherViewsState`, tests du
  rechargement de la configuration et du menu Alimentation sans délai réel,
  `options_*.png` au tableau des goldens. Puis recherche de MAKO, d'`umu-run`,
  des extensions Flatpak et du Proton d'un jeu (`config.vdf`) en asynchrone, et
  exceptions écrites dans `AGENTS.md` (journal, `/proc` et cgroups,
  `ApplicationLaunchSpec`). Puis `StoreException` à la sortie de `ConfigLoader`,
  recherche de la socket Sway en asynchrone et gardes `ref.mounted` testées
  (`test/notifier_disposal_test.dart` : 35 des 49 gardes font échouer un test
  quand on les retire).
- [ ] **Audit des règles, reste à faire** :
  - FFI synchrone sur l'isolate UI : Xlib (`linux_x11_session.dart`), à passer
    dans un isolate et à valider sur la Legion Go.
- [x] **`AppController` découpé (22/12/2026)** : il garde la session, ses
  transitions et sa fin. Le reste est dans `lib/src/lifecycle/` :
  `lifecycle_events.dart`, `overlay_mode.dart`, `launch_state.dart`,
  `launch_pipeline.dart`, `session_cleanup.dart`, `pause_controller.dart`,
  `display_waker.dart`, `paused_session_recovery.dart`,
  `overlay_coordinator.dart`. À valider sur la console.
- [x] **Guide et fin de session : deux bugs (22/12/2026)** : un *Retour au
  launcher* qui échoue rend la manette à l'application qui tourne encore (ou
  réaffiche le menu Guide si elle ne peut pas être rendue) ; une session finie
  pendant une opération du Guide ne laisse ni menu, ni état, ni erreur. Tests
  dans `test/lifecycle_controller_test.dart`. À valider sur la console.
- [ ] **Deux libérations de la manette en même temps** : le nettoyage d'une fin
  de session peut libérer pendant qu'une libération du Guide est en cours. Avec
  l'entrée evdev, la seconde reçoit `busy` et affiche à tort « manette
  confisquée » (`GuideInputCoordinator.release`). InputPlumber le tolère.
- [x] **Revue d'architecture (oct. 2026)** : audio derrière `SoundOutputPort`
  (plus de `Platform.is…` ni d'import ALSA hors du provider et de
  l'implémentation Linux) ; `ShellController` découpé en une classe par
  surface (`app/shell/input/`) ; modales dans un emplacement unique ;
  `audio/` et `catalog/` rangés sous `features/` ; thème, traductions et
  dossier d'assets lus par `LauncherScope` au lieu d'être passés de
  constructeur en constructeur. Écartés après examen : fusionner
  `launcher_linux_ffi` dans `launcher_input_linux` (le FFI sert aussi le
  cycle de vie et l'audio), supprimer les `*_container.dart` (ils portent les
  `select` fins et laissent les écrans purs testables), remplacer le routage
  des touches par le focus Flutter (la manette passe par evdev, et le Guide
  vit dans une seconde `FlutterView`).

- [x] **Clés texte des réglages ensemble/liste** : les `*KeyProvider`
  (`join('\u0000')`) sont remplacés par des providers qui rendent des
  `ValueSet` / `ValueList` (`lib/src/shared/collections/`), filtrés par
  l'égalité de contenu de Riverpod.

- [x] **Revue des rebuilds et de l'état (22/12/2026)** : modales et menu rapide
  abonnés ligne par ligne ; `TouchRouter` et `SessionFollower` sortis du shell ;
  `HomeLayout` / `StatusBarPrefs` au lieu de `Settings` à moitié remplis ;
  écoutes réseau et batteries fermées quand rien ne les affiche ; « il y a … »
  du dernier lancement rafraîchi chaque minute ; erreur de la page *Manettes*
  traduite et effacée quand la manette répond. Règles :
  `docs/guide-developpeur.md` § 4 et 5.
- [x] **`Settings`** : chaque champ est vérifié (TOML, `copyWith`, `merge`, `==`)
  par `test/settings_merge_test.dart`, qui échoue si un champ y manque.
- [ ] **Menu rapide agrandi (150 %)** : vérifier sur la cible que la ligne
  sélectionnée reste visible en dépliant *Avancé* (défilement réécrit,
  `QuickReveal`, sans test dédié pour ce cas).

- [x] **Mise en conformité avec les nouvelles règles d'analyse** (2026-12-22) :
  fait, `flutter analyze` ne signale plus rien ; `launcher_ui` n'importe plus
  `dart:io`.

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
- [x] **Tests rouges sous Windows (`PosixSignals`)** : `LinuxProcess` ne
  résout plus `PosixSignals.instance` à la construction mais à l'usage ;
  `retained_session_*`, `options_navigation` et `launch_history` passent sur
  toute machine.
- [x] **`CompositorPort`** : `AppController` ne construit plus de commande
  Sway ; `SwayCompositor` (`lib/src/sway/sway_compositor.dart`) implémente le
  contrat, sélection unique dans
  `lib/src/providers/compositor_providers.dart`.
- [x] **Connexion à Sway refusée** : `SwayEventClient` exigeait une liste en
  réponse à `SUBSCRIBE`, Sway rend un objet (`{"success": true}`) ; depuis
  `e6db416` le lancement d'applications était désactivé sous Sway. Corrigé et
  vérifié contre un vrai Sway headless (lancement, pause, reprise,
  récupération après crash).
- [x] **`AppController.dispose()` pendant une opération** : une fermeture
  encore en cours publiait un état sur un flux fermé et s'interrompait avant
  la fin du nettoyage. `LifecycleEvents` ignore ce qui arrive après `close`.
- [ ] **À valider sur la Legion Go après le découpage du cycle de vie** (testé
  sous gamescope avec des faux seulement) : lancement d'un jeu Steam (second
  Xwayland), Guide, retour au jeu, fermeture, réglages d'affichage du menu
  rapide (session X11 désormais sans lecture d'événements).

## Documentation périmée

- [x] `README.md` (table des couches) pointait l'UI vers `lib/src/ui/*`, qui
  n'existe plus : remplacé par `lib/src/features/*` et `lib/src/shared/`.

- [x] `AGENTS.md` indique « pas de remote », alors qu'`origin`
  (github.com:Thomas-Sohier/launcher) existe.
- [x] `docs/monorepo.md` dit que les captures « divergent déjà des
  références » ; elles passent toutes désormais (`dart run tool/check.dart
  --goldens`).

- [x] **Streaming distant retiré** (packages `launcher_*` du client de stream, source
  du catalogue, page Paramètres, session « stream », helper C) : le launcher ne
  gère plus que les applis locales.

## Journal (`launcher.log`) — à valider sur la cible

- [x] Sur la Legion Go, `launcher.log` se crée et stderr arrive dans
  `journalctl --user` (22/12/2026).
- [ ] Rotation de `launcher.log` à vérifier sur la Legion Go.
- [ ] Les logs de l'isolate evdev (`input_isolate.dart`) et du worker audio ne
  passent pas par le fichier (un isolate n'hérite pas des listeners ; le worker
  audio écrit sur stderr seul) : relayer par message au besoin.
- [ ] Les erreurs C/GTK de la fenêtre Guide natives restent dans le seul
  journal systemd.

## Menu rapide & InputPlumber (C2) — à valider sur la cible

- [x] **`InterceptMode` réel** : vérifié sur la Legion Go (21/12/2026),
  `SetInterceptActivation` remplace l'activation précédente. Le launcher ne
  pose plus que le Guide (Legion L ouvre le menu de pause en jeu).
- [x] **Legion R (menu rapide) pendant une appli** : lu sans grab sur la
  manette virtuelle Xbox 360 d'InputPlumber (Guide + A ; le vrai Guide est
  capté en amont). À valider sur la cible : nom du nœud, et effet du Guide + A
  reçu par le jeu.
- [ ] **Manette Xbox 360 posée au démarrage** (`SetTargetDevices xb360
  keyboard mouse`, vérifié à la main le 21/12/2026 : sans Steam, `deck-uhid`
  ne crée aucun nœud et les applis non-Steam, Nightjar ou Ryujinx, n'ont pas
  de manette) : vérifier qu'un jeu Steam ne voit pas deux manettes (la nôtre
  et celle de Steam Input).
- [ ] **Bascule de volume** : lue sur *AT Translated Set 2 keyboard* (déduit
  des capacités evdev, pas encore observé à l'appui) ; à confirmer sur la
  Legion Go, et aucun double pas si InputPlumber l'envoie aussi par D-Bus.
- [x] **Apprentissage du bouton Guide sous InputPlumber** : non supporté ;
  `InputService.canLearn` est faux et Paramètres/Manettes affichent un
  message traduit au lieu d'attendre.
- [ ] **Aucun double événement vers le jeu** : en mode `pass`, Legion L/R ne doivent pas atteindre le jeu ; en mode `always`, rien ne doit fuiter.
- [ ] **Luminosité via logind** : `Session.SetBrightness("backlight", <nom>, n)` sur `/org/freedesktop/login1/session/auto` sans polkit sous Bazzite ; lecture dans `/sys/class/backlight`.
- [x] **TDP** : noms D-Bus confirmés, valeur appliquée sur la Legion Go
  (22/12/2026) ; l'interface n'existe qu'en profil `custom`.
- [ ] **Menu rapide pendant une appli** : la fenêtre Guide s'affiche-t-elle au-dessus du jeu sans lui voler le rendu, et le focus revient-il au jeu à la fermeture (gamescope, étape 4) ?
- [ ] **Binding menu rapide configurable** pour evdev (`NavKey.quickMenu` n'y est jamais émis), et diagnostic *Manettes* (`onInput`) vide sous InputPlumber, apprentissage du bouton Guide indisponible.
- [ ] **Isolation InputPlumber** : `neutralState` et la couverture hotplug sont déclarés vrais (InputPlumber gère la manette composite), à confirmer.
- [x] **Filtre d'image gamescope (Q6)** : `GAMESCOPE_NEW_SCALING_FILTER` écrit
  depuis le menu et relu sur la Legion Go (22/12/2026).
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
- [x] **Overlay mangoapp (Q7)** : relit son fichier à chaud, niveau *FPS* affiché
  pendant Prey (22/12/2026).
- [ ] **Overlay mangoapp, reste à voir** : contenu des niveaux `compact` et
  `detail`.
- [x] **Profil de performance par jeu (Q5)** : appliqué au lancement et profil par
  défaut remis à la sortie (journal de la Legion Go, 22/12/2026).
- [ ] **Profil par jeu, reste à voir** : GPU rendu en `auto`, pas de clignotement à
  la pause/reprise par le Guide. Un échec au lancement n'est pas affiché ; pas de
  profil d'économie d'énergie à l'accueil.
- [x] **Profil dans le menu rapide (Q8)** : TDP, filtre et HUD réglés en direct
  pendant Prey et enregistrés (22/12/2026).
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
  gamescope sans prendre le focus ; sous Sway, `guide_window.cc` compilé avec
  `gtk-layer-shell` (absent du PC de développement : cette branche n'a pas été
  compilée) ; pilotes de manette qui n'émettent pas d'uevent quand la charge
  baisse (pas d'alerte avant le retour au launcher).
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
- [x] **InputPlumber à 12,5 Hz** : installé le 22/12/2026, 5,8 % d'un cœur au
  lieu de 13 à 14 % (`BUGS.md`).
- [x] **Reprendre la manette quand InputPlumber redémarre** : cibles et mode
  d'interception reposés au retour du service, essais bornés.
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
- [x] **Configuration du jeu en 4 catégories (Lot 2, 23/12/2026)** : refonte de
  `GameConfigPage` en 2 colonnes (*Performance*, *Affichage et graphismes*,
  *Manette et gyro* masquée si non supportée, *Résumé* en mode par jeu avec
  liste des overrides actifs et *Tout réinitialiser sur le global*), mode
  Simple/Complet (`quickMenuComplete`), garde-fous discrets FSR+OptiScaler et
  MAKO+OptiScaler FG, navigation barre latérale/contenu + `L/R` catégorie, et
  correction de la dépendance circulaire Riverpod dans `gameConfigNavProvider`.
