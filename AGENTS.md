# AGENTS.md — switch_launcher

Launcher d'applis Flutter pour Linux/Sway, réplica de l'écran d'accueil Switch,
piloté manette, avec overlay « Guide » qui met l'appli en cours en pause
(`SIGSTOP`). Projet **perso, mono-développeur**. Cible : PC x86-64 Debian 12,
session kiosk Sway.

> Doc produit complète : `README.md` (anglais, par défaut) et `README.fr.md`
> (français). Spécification : `docs/SPEC.md`.
> Ce fichier couvre **comment lancer, builder et tester**, plus les règles de
> code, de portabilité et de tenue de la documentation.

## Toolchain

- **Flutter n'est PAS dans le PATH.** Il vit dans `~/flutter`. Préfixer chaque
  session :
  ```bash
  export PATH="$HOME/flutter/bin:$PATH"
  ```
- SDK Dart ≥ 3.9 / Flutter ≥ 3.47 (requis par la `ViewCollection` du Guide).
- La chaîne C/C++ (compilateur, cmake, ninja, via apt) n'est nécessaire que
  pour les **builds natifs** et les **tests C++** de `native/`, pas pour les
  tests Dart et Flutter.
- L'exécutable Linux est l'embedder C++ de `native/embedder`, construit par
  `tool/build_embedder.dart`. Il n'y a pas de dossier `linux/` : ne pas lancer
  `flutter create`, qui le recréerait. `flutter run` et `flutter build linux` ne
  servent donc pas (développement avec rechargement à chaud :
  `docs/guide-developpeur.md`). Le moteur release est téléchargé par le build
  et vérifié contre `tool/flutter_engine_pins.json` ; après un changement de
  Flutter, `dart run tool/fetch_flutter_engine.dart --pin`.

## Commandes courantes

```bash
export PATH="$HOME/flutter/bin:$PATH"

flutter pub get              # dépendances (après clone / changement pubspec)
dart run tool/check.dart     # tout : format + analyze + tests packages, app et C++ (avec cache + bundles)
dart run tool/check.dart --changed  # incrémental : seulement paquets, natifs et tests impactés depuis origin/main
dart analyze                 # lint seul (analysis_options.yaml : casts, inférence et types stricts)
flutter test                 # tests de logique pure (pas de matériel/Sway)
dart run tool/rebuild_bench/run.dart  # rebuilds par action (Sway sans écran, fausses applis)
dart run tool/build_embedder.dart --mode=release  # bundle incrémental : build/embedder/release/bundle (--reconfigure force CMake)
dart run tool/release.dart --dry-run  # répétition d'une release (§ Versions et releases)
```

`tool/check.dart` lance ses étapes en parallèle (au plus 4 à la fois) et
affiche la sortie de chacune d'un bloc. Il garde un cache par hash de contenu
dans `.dart_tool/check_cache/` (`--no-cache` le contourne), regroupe les tests
Flutter compatibles en bundles parallèles (`--no-bundle` les isole), et accepte
`--changed` (`--base=<ref>`), `--shard=<k>/<n>`, `--concurrency=<N>`,
`--goldens` et `--require-native`.

Deux de ces étapes configurent, construisent (Ninja, Debug) et testent (ctest)
`native/daemon` et `native/embedder`, l'embedder sans moteur Flutter (mode
*stub*, rien n'est téléchargé). Les dossiers `build/check/<projet>` sont gardés
pour la construction incrémentale, à part de ceux du déploiement. Sous Windows,
ou sans cmake, ninja ou compilateur C++, elles sont sautées et le résumé final
le dit. Une bibliothèque de développement manquante fait échouer l'étape, et
CMake la nomme (l'embedder demande `wayland-client`, `wayland-egl`,
`wayland-cursor`, `wayland-protocols`, `wayland-scanner`, `xkbcommon`, `egl`,
`glesv2`, `x11`).

Hook pre-push, à activer soi-même dans son clone (il lance `tool/check.dart
--changed` et refuse le push en cas d'échec) :

```bash
git config core.hooksPath tool/hooks   # git push --no-verify passe outre une fois
```

## Tester visuellement (sans machine cible)

Le projet n'a **pas besoin de Sway ni de manette** pour prévisualiser l'UI. Le
test `test/screenshot_test.dart` rend le vrai arbre de widgets en headless et
compare les PNG de `test/goldens/`. Utiliser `--update-goldens` uniquement
après une revue visuelle volontaire.

```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter test --update-goldens test/screenshot_test.dart
```

Écrans générés dans `test/goldens/` (états au repos : la tuile ou le bouton
visé est soulevé, aucune animation n'est figée à mi-course) :

| Fichier | Vue |
|---|---|
| `home_1280x720.png` | accueil, petit écran |
| `home_1920x1080.png` | accueil, 1080p |
| `home_3440x1440.png` | accueil, ultrawide |
| `home_launching_1920x1080.png` | écran de lancement plein écran sans jaquette : couleurs de la jaquette générée, titre, barre de progression, rappel **B** |
| `home_launching_profile_1920x1080.png` | même écran avec le profil du jeu : « 60 FPS · 15 W · FSR », rappels **Y** et **B** |
| `home_launching_artwork_1920x1080.png` | écran de lancement avec jaquette 16:9 (nette au centre, floutée en fond) ; images de `test/fixtures/launch/` |
| `home_launching_portrait_1280x720.png` | jaquette portrait, titre long sur deux lignes, interface à 150 %, **Y** déjà pressé |
| `toast_info_1920x1080.png`, `toast_error_1920x1080.png` | toast de confirmation (accent) et d'échec (rouge) par-dessus l'accueil |
| `level_osd_volume_2560x1600.png` | indicateur de volume (OSD) en haut à gauche : icône, barre de niveau, « 45 % » |
| `home_last_launch_1920x1080.png` | accueil avec historique : « Dernier lancement : RetroArch · il y a 2 h · 12 h jouées » dans la bande vide sous la rangée |
| `home_dock_1920x1080.png` | accueil, focus sur le dock |
| `home_tv_1920x1080.png`, `home_grid_tv_1920x1080.png` | sur un téléviseur, interface à 130 % et cinq tuiles portrait par rangée : accueil (français) avec la date sous l'heure, le Bluetooth coupé donc absent, la tuile *Tous les logiciels* sélectionnée (trois jaquettes, « 38 ») et le bouton Steam ; puis grille de deux rangées de six tuiles, d'un bord à l'autre |
| `home_favorites_1920x1080.png` | accueil, rangée des favoris (Y) |
| `home_all_software_1920x1080.png` | rangée coupée à la limite par défaut (12), tuile « Tous les logiciels » sélectionnée (trois jaquettes et le nombre) |
| `home_all_software_grid_1920x1080.png` | grille « Tous les logiciels » filtrée (Steam), rappel « R ‹ Steam · 7 › » |
| `home_folders_before_click_1920x1080.png` | accueil, tuiles dossier |
| `home_folder_local_after_click_1920x1080.png` | dossier « PC local » ouvert en grille |
| `status_battery_charging_2560x1600.png`, `status_battery_low_2560x1600.png` | barre d'état avec la batterie de la machine : 64 % en charge (éclair), 11 % (chiffre en rouge) |
| `home_status_bar_1920x1080.png` | barre d'état complète : filaire, trois manettes (pleine, en charge, critique), horloge et date dessous ; batterie la plus basse rappelée dans le pied de page |
| `overlay_1920x1080.png`, `overlay_2560x1600.png` | menu Guide, panneau à gauche : heure et batteries, jaquette, « En pause depuis 12 min · session de 1 h 12 », six actions, rappels B/Y/A |
| `switch_game_1920x1080.png`, `close_game_confirm_1920x1080.png` | depuis le menu Guide : liste des 3 derniers jeux, confirmation « Fermer le jeu » |
| `power_menu_1920x1080.png` | menu Alimentation du dock |
| `options_menu_1920x1080.png`, `options_details_1920x1080.png` | menu Options d'une tuile (X) : *Informations* sélectionnée, *Retirer de la liste*, *Fermer le logiciel* ; puis le panneau Informations (source, profil, commande, identifiant) |
| `options_details_energy_1920x1080.png` | panneau Informations avec la consommation mesurée : moyenne, puis TDP 10 W à 40 FPS et TDP 15 W (watts, autonomie, charge GPU, luminosité) |
| `quick_menu_2560x1600.png` | menu rapide, onglet *Réglages*, à droite (français) : heure et batteries, jauges de luminosité et volume, sortie audio, tuiles Wi-Fi / Bluetooth / Avion, tunnel WireGuard, tuiles Mode nuit, Microphone, Pavé tactile et Gyroscope |
| `quick_menu_brightness_2560x1600.png` | même menu, *Luminosité* sélectionnée (marge haute dégagée sous l'en-tête) |
| `quick_menu_external_screen_2560x1600.png` | même menu avec un écran externe branché : *Luminosité* grisée, avec la raison ; *Sortie audio* « HDMI / DisplayPort », icône écran et nom long du téléviseur coupé |
| `quick_menu_graphics_mako_2560x1600.png`, `quick_menu_graphics_optiscaler_2560x1600.png` | onglet *Graphismes* : micro-barre pipeline actif (`OptiScaler → MAKO`), dépliants exclusifs pleine hauteur avec sous-titre de catégorie (MAKO ouvert / OptiScaler replié, puis inversement avec jauge *Netteté OptiScaler*) |
| `quick_menu_perf_tab_2560x1600.png` | onglet *Performance* : profil (défaut / Prey), mesures en direct, ventilateur, consommation du jeu, puis mode, TDP, *Limite d'images* sélectionnée, rafraîchissement |
| `quick_menu_saving_2560x1600.png` | onglet *Performance* sur batterie : estimation sous la puissance, « 48 IPS · 144 Hz », *Optimiser ce jeu*, carte *Pour tenir plus longtemps* |
| `quick_menu_accent_violet_2560x1600.png` | menu rapide en jeu avec couleur d'accentuation *Violet* |
| `quick_menu_advanced_2560x1600.png` | onglet *Performance*, *Plus de réglages* déplié et défilé : consommation du jeu, mode, TDP, limite d'images, rafraîchissement, GPU, boost, SMT, ombrage demi-taux, *Cœurs CPU* sélectionné |
| `quick_menu_home_1280x720.png` | menu rapide depuis l'accueil, petit écran : *Profil par défaut*, pilule Wi-Fi sélectionnée |
| `quick_menu_enhancements_1920x1080.png` | menu rapide depuis l'accueil avec deux options ajoutées : *Génération d'images* (×2, sélectionnée) et *Mesures de MAKO* (interrupteur) |
| `settings_graphics_1920x1080.png`, `settings_graphics_missing_1920x1080.png` | Paramètres › Perfs & profils jeux › Graphismes (français) : chaîne active, réglages OptiScaler et MAKO, *Multiplicateur* de MAKO épinglé au menu rapide ; puis FSR 4 « Non configuré » et MAKO « Non installé » |
| `quick_menu_enhancement_blocked_1920x1080.png` | menu rapide sur un jeu Steam : *Génération d'images* grisée, avec la raison |
| `help_bubble_1920x1080.png`, `help_bubble_ui_scale_150_1280x720.png` | bulle d'aide de *Génération d'images*, puis la même à 150 % sur petit écran |
| `system_status_strip_1920x1080.png` | bandeau heure, deux manettes et batterie « 64 % · 2 h 10 » seul sur un panneau |
| `release_notes_1920x1080.png` | notes de version avant d'installer une mise à jour : *Scroll*, *Cancel*, *Install* |
| `phone_import_1920x1080.png`, `phone_import_ui_scale_150_1280x720.png` | import WireGuard depuis un téléphone (français) : QR code, lien en clair, mise en garde ; puis à 150 % sur petit écran, fenêtre réduite pour tenir |
| `tunnel_confirm_1920x1080.png` | tunnel reçu du téléphone : nom, serveur, adresses, « Tout le trafic… », *Annuler* sélectionné |
| `power_confirm_1920x1080.png` | confirmation « Confirmer : Éteindre » (*Annuler* / *Oui, éteindre*) |
| `home_retained_local_1920x1080.png` | session locale conservée, en première tuile « En pause » |
| `session_switch_1920x1080.png` | confirmation « Fermer le logiciel ? » (A sur une autre tuile pendant une session) |
| `keyboard_letters_1920x1080.png`, `keyboard_symbols_1920x1080.png` | clavier virtuel AZERTY par-dessus les Paramètres : couche lettres (compteur « 20 / 40 ») et couche symboles avec une longue commande défilée jusqu'au curseur |
| `keyboard_ui_scale_150_1280x720.png`, `keyboard_shift_2560x1600.png` | clavier virtuel à 150 % sur petit écran (vide, **OK** grisé) ; QWERTY, majuscules verrouillées, **OK** visé |
| `controllers_empty_1920x1080.png`, `controllers_one_1920x1080.png`, `controllers_multiple_1920x1080.png` | page Manettes : aucune manette, une manette, plusieurs manettes avec pastilles de batterie |
| `controllers_bluetooth_1920x1080.png`, `controllers_hub_1280x720.png`, `controllers_bluetooth_off_1280x720.png` | page Manettes avec appareils Bluetooth (une manette Bluetooth porte l'icône manette), vue compacte 720p et Bluetooth coupé |
| `settings_1920x1080.png`, `settings_content_1920x1080.png`, `settings_learning_1920x1080.png` | Paramètres : focus sur la barre latérale, focus dans le panneau de droite, et superposition d'apprentissage du bouton Guide |
| `settings_profile_1920x1080.png`, `settings_profile_1280x720.png` | Paramètres › Profil : carte profil, statistiques d'activité, identité et avatar (1080p et 720p) |
| `settings_profile_picture_1920x1080.png` | Paramètres › Profil › Choisir une image… : navigateur en mode image (images avant sous-dossiers, pas de « Utiliser ce dossier ») |
| `settings_appearance_1280x720.png`, `settings_brightness_1280x720.png`, `settings_accent_custom_1280x720.png` | Paramètres › Apparence (720p) : palette d'accents, luminosité et mode nuit, puis accent personnalisé |
| `settings_home_1280x720.png`, `settings_audio_1280x720.png`, `settings_audio_unavailable_1280x720.png` | Paramètres › Accueil (720p) et Audio (720p, sortie audio et volume principal, puis sorties indisponibles) |
| `settings_controllers_1280x720.png`, `settings_controllers_bottom_1280x720.png`, `settings_controllers_none_1280x720.png` | Paramètres › Manettes (720p) : haut (manettes détectées, profil virtuel, capteurs), bas (vibration, LEDs RGB), et aucune manette |
| `settings_power_display_1280x720.png`, `settings_power_battery_1280x720.png`, `settings_power_eco_1280x720.png` | Paramètres › Énergie & écran (720p) : écran/dock, batterie/profil secteur-batterie, et mode Éco automatique ; *Ce qui compte le plus* en tête |
| `game_config_global_1280x720.png`, `game_config_game_1280x720.png` | Paramètres › Perfs & profils jeux : vue globale et profil d'un jeu |
| `game_config_page_global_1280x720.png`, `game_config_page_graphics_1280x720.png`, `game_config_page_controller_1280x720.png`, `game_config_page_summary_1280x720.png` | route dédiée `/game-config` : onglets Performances, Graphismes, Manette et Résumé |
| `game_config_all_performance_1280x2600.png`, `game_config_all_graphics_1280x2600.png`, `game_config_all_graphics_game_1280x2600.png`, `game_config_all_controller_game_1280x2600.png` | captures longues (hauteur complète) de tous les réglages Performances, Graphismes (global et jeu) et Manette |
| `mockup_01_home_1280x720.png`, `mockup_01_home_2560x1600.png`, `mockup_01_home_3440x1440.png` | comparaisons maquette 01 : accueil en 720p, 1600p (Legion Go) et ultrawide |
| `mockup_02_options_1280x720.png`, `mockup_02_options_details_1280x720.png`, `mockup_03_power_1280x720.png`, `mockup_04_guide_1280x720.png` | comparaisons maquettes 02 à 04 : Options, Informations d'une tuile, Alimentation et menu Guide |
| `mockup_05_quick_controls_1280x720.png`, `mockup_06_quick_graphics_1280x720.png`, `mockup_07_quick_performance_1280x720.png`, `mockup_30_quick_violet_1280x720.png` | comparaisons maquettes 05 à 07 et 30 : menu rapide (Contrôles, Graphismes, Performances, variante Violet) |
| `mockup_17_library_1280x720.png`, `mockup_17_library_bottom_1280x720.png`, `mockup_18_applications_1280x720.png`, `mockup_19_application_1280x720.png`, `mockup_19_application_bottom_1280x720.png`, `mockup_20_add_application_1280x720.png` | comparaisons maquettes 17 à 20 : Bibliothèque, Applications, page d'une application (haut/bas) et ajout d'application |
| `mockup_25_connections_1280x720.png`, `mockup_26_connections_devices_1280x720.png`, `mockup_27_wifi_network_1280x720.png`, `mockup_28_wifi_network_readings_1280x720.png` | comparaisons maquettes 25 à 28 : Connexions (haut et appareils), page d'un réseau Wi-Fi et ses relevés |
| `mockup_29_system_1280x720.png`, `mockup_29_system_bottom_1280x720.png`, `mockup_29_system_health_1280x720.png` | comparaisons maquette 29 : Système & appareil (haut, bas et Santé des services) |
| `settings_applications_1920x1080.png`, `settings_applications_empty_1920x1080.png` | Paramètres › Applications : la liste (avec et sans jaquette), puis vide |
| `settings_add_application_1920x1080.png`, `settings_add_application_file_1920x1080.png`, `settings_add_application_empty_1920x1080.png` | Paramètres › Applications › Ajouter une application (français) : Flatpak, bureau et programmes dans une liste, « Déjà ajoutée » et « Déjà à l'accueil » ; ligne « Choisir un fichier… » ; rien d'installé |
| `settings_application_page*.png` | Paramètres › Applications › une application : haut, « Bouton Guide » en cours de réglage, bas, et 150 % en 1280x720 |
| `settings_remove_confirm_1920x1080.png` | confirmation « Retirer » une application |
| `settings_appearance_1920x1080.png` | Paramètres › Accueil, ligne « Ordre des tuiles » sélectionnée |
| `settings_appearance_accent_1920x1080.png` | Paramètres › Apparence : bloc des couleurs d'accent encadré en entier, *Cyan Bazzite* cochée ; puis « Taille de l'interface », « Animations de l'interface », « Menu rapide complet par défaut », luminosité et mode nuit |
| `settings_accent_editing_1920x1080.png` | même page, accent en cours de réglage : *Emerald* visée dans la grille, *Cyan Bazzite* toujours cochée, rappels quatre directions, **A** OK, **B** Cancel |
| `settings_appearance_volume_1920x1080.png` | Paramètres › Audio, « Volume des effets » sélectionné : barre de niveau, pourcentage, chevrons |
| `settings_screen_off_1920x1080.png` | Paramètres › Énergie & écran, « Extinction de l'écran » sélectionnée (session gamescope dédiée seulement) |
| `settings_charge_limit_1920x1080.png` | Paramètres › Énergie & écran (français), « Limite de charge » sélectionnée (batterie qui le permet seulement) |
| `settings_status_bar_1920x1080.png` | Paramètres › Accueil, section « Barre d'état et raccourcis », ligne « Horloge » sélectionnée |
| `settings_row_limit_1920x1080.png` | Paramètres › Accueil, « Tuiles par rangée » en cours de réglage (chevrons, rappels ←/→, L/R, A, B) |
| `settings_ui_scale_1920x1080.png` | Paramètres › Apparence, « Taille de l'interface » en cours de réglage (125 %, rappels L/R ±25 %) |
| `home_ui_scale_150_1280x720.png`, `settings_ui_scale_150_1280x720.png` | accueil (horloge masquée, date seule à droite) et Paramètres à 150 % sur un petit écran |
| `settings_games_1920x1080.png`, `settings_game_folders_1920x1080.png`, `settings_game_folder_browser_1920x1080.png` | Paramètres › Bibliothèque : catégorie (sous-menu « Sources automatiques », dossiers locaux, configuration des jeux), sous-page des dossiers de jeux, navigateur |
| `settings_connections_1920x1080.png` | Paramètres › Connexions (français) : interrupteurs Wi-Fi et Bluetooth, réseau et appareil en service, tunnel WireGuard |
| `settings_wifi_1920x1080.png`, `settings_bluetooth_1920x1080.png`, `settings_wireguard_empty_1920x1080.png` | Paramètres › Connexions : liste des réseaux (en service, enregistré, ouvert, à identifiant, protégé), liste des appareils, WireGuard sans tunnel |
| `settings_wifi_network_1920x1080.png`, `settings_wifi_network_bottom_1920x1080.png` | page d'un réseau Wi-Fi (français) : *Déconnecter*, *Bande* sélectionnée, *Rester sur cette borne*, *Oublier*, puis les informations de la connexion ; bas de la page, *Adresse MAC* sélectionnée |
| `settings_wifi_network_stays_1920x1080.png`, `settings_wifi_stays_help_1920x1080.png` | même page, *Rester sur cette borne* activé et sélectionné, rappel **+** ; puis sa bulle d'aide |
| `settings_wifi_band_1920x1080.png` | choix de la bande, par-dessus la page du réseau : *Automatique* sélectionné, 2,4 GHz, 5 GHz en service, 6 GHz |
| `settings_about_1920x1080.png` | Paramètres › Système › Informations système (sous-menu en lecture seule avec fil d'Ariane) : machine, système, noyau, démarré depuis, disque, affichage, adresse IP |
| `diagnostics_journal_1920x1080.png` | Paramètres › Système › Journal (français) : filtres *Niveau* et *Domaine*, lignes info, avertissement, erreur et débogage, erreur sélectionnée avec son détail, liste qui défile |
| `diagnostics_health_1920x1080.png` | Paramètres › Système › État du système (français) : les huit services, actifs, indisponible, en avertissement et en erreur ; *Stockage* faible sélectionné (« 3,2 Go libres (8 %) ») |
| `settings_statistics_1920x1080.png` | Paramètres › Profil › Statistiques d'activité (français) : résumé, jeux les plus joués, derniers lancements |

Pour écouter les effets sonores (synthétisés, joués via ALSA) :
`dart run tool/play_sounds.dart` ; `--wav build/sounds` les exporte en WAV.

**Workflow de revue visuelle pour l'agent** : lancer la commande ci-dessus,
puis lire les PNG de `test/goldens/` pour regarder le rendu. C'est la façon de
valider un changement d'UI sans la cible.

> Note : `test/failures/` est produit par un golden strict qui a échoué ; on
> peut l'ignorer / le nettoyer, ce n'est pas une source de vérité.

## Lancer sur la cible (résumé)

Déploiement via `./deploy/install.sh {build|binary|system|user|all}`. Détails,
manette xpadneo, session kiosk et dépannage SSH : voir `README.fr.md` §Installation et
§Dépannage rapide.

**Legion Go (Bazzite / gamescope)** : build sur le serveur, déploiement,
lancement d'un essai, contrôle et restauration de l'état de la console →
**`docs/legion_go_runbook.md`**. Le lire avant toute action sur la console,
et le compléter dès qu'une commande ou un piège nouveau apparaît. Les bugs
constatés et pas encore corrigés vont dans **`BUGS.md`**.

## Documentation — règle permanente

**Toute modification fonctionnelle met à jour la doc dans le même changement.**
Pas de « je documenterai après » : une doc périmée est un bug.

- **`README.md` (anglais) et `README.fr.md` (français) toujours à jour,
  ensemble** : même plan et même contenu, libellés de l'interface repris de
  `lib/src/i18n/strings.dart`. Répercuter le changement dans les sections
  concernées des deux (`Ce que vous pouvez faire`, `Contrôles`, `Installation`,
  `Configuration`, `Dépannage rapide`, `Développement & tests`,
  `Documentation`). Si le comportement change, la ligne change dans les deux README.
- **`TODO.md` si la tâche y figure** : cocher la case (`- [x]`) ou mettre
  l'entrée à jour quand la tâche est traitée. Ajouter au `TODO.md` les points
  relevés en passant (incohérences, dette, à-valider-sur-la-cible) au lieu de
  les laisser uniquement dans la conversation.
- **Autres docs** : `docs/SPEC.md` (spécification), `docs/ui-architecture.md`,
  `docs/monorepo.md`, `docs/plan/*.md` quand le périmètre concerné bouge.
- **Aucun style à la main dans un widget** : texte, couleur, décoration, rayon,
  ombre et espacement viennent de `context.style`
  (`packages/launcher_ui/lib/src/theme/`, détail dans `docs/ui-architecture.md` § Thème). Un besoin non couvert = un
  nouveau rôle dans le thème ; `test/theme_debt_test.dart` le vérifie, et
  refuse aussi les longueurs chiffrées (`EdgeInsets`, `SizedBox`, `Radius`) et
  les calculs sur un rôle du thème (`gap * 1.5`).
- **Aucune durée d'animation écrite dans un widget** : elles viennent de
  `context.motion`, nul quand les animations sont coupées ;
  `test/motion_debt_test.dart` le vérifie.
- **Widgets partagés dans `packages/launcher_ui`** : présentation seule (textes
  traduits, chemins résolus, valeurs simples), sans Riverpod ni import de
  l'application ; l'application les compose.
- **Renommages / chemins / commandes** : chercher toutes les mentions
  (`rg 'ancien-nom'`) et les corriger partout, y compris dans ce fichier.
- Une commande, un chemin de fichier ou un chiffre cité dans la doc doit être
  vérifié (exécuté ou lu), pas recopié de mémoire.

## Portabilité — contrats d'abord

Le projet vise Linux/Sway aujourd'hui, mais **tout ce qui touche au système
doit rester remplaçable** : un contrat (interface Dart) d'un côté, une
implémentation par plateforme de l'autre, et **un seul** endroit qui choisit.
Objectif : un futur portage (Windows déjà partiellement là, macOS, un autre
compositeur) doit être **additif** — un fichier + une ligne — et non une chasse
aux `Platform.is…` dans tout le code.

### Règles

- **Un contrat par capacité système**, nommé `<Domaine>Port` (`abstract
  interface class`), dans la couche qui l'utilise (`features/<x>/application/`).
  Le contrat ne mentionne ni OS, ni binaire, ni chemin : il parle en intentions
  (`execute(PowerAction)`, `launch(...)`), pas en commandes.
- **Le contrat a ses propres objets** : tout ce qui le traverse est un type de
  la couche d'abstraction (`PowerAction`, `NetworkStatus`,
  `ControllerBattery`), jamais un type emprunté à la couche technique. Aucun
  chemin de fichier, URI `file:`, argv, JSON, code de sortie ou type
  d'exception interne ne franchit la frontière : **l'implémentation traduit
  dans les deux sens** (`AlsaException` → `SoundOutputException`, échec de
  `systemctl` → `PowerExecutionException`). Les types techniques
  (`CommandPower`, `AlsaPlayback`) restent internes à l'implémentation.
  **Exception** : `ApplicationLaunchSpec` (programme, arguments, dossier,
  environnement) traverse les contrats du catalogue, des jeux, des systèmes
  graphiques et du lancement. Lancer un programme est l'objet même de ces
  contrats. L'interface ne s'en sert que pour l'afficher (*Informations*).
- **Corollaire** : si un paramètre n'existe que pour satisfaire
  l'implémentation — chemin de cache, dossier temporaire, format de sortie — il
  est du mauvais côté de la frontière. Il appartient à l'appelant (cache et
  validation dans l'app), pas au contrat.
- **Une implémentation par plateforme** : `<os>_<capacité>.dart`
  (`linux_power.dart`, `windows_power.dart`, `macos_power.dart`). Une base
  commune (`CommandPower`, `ManualInputService`…) factorise ce qui est
  réellement partagé — point d'injection, contrat d'erreur — jamais la logique
  d'un OS.
- **Sélection unique dans un provider dédié** (`providers/*_providers.dart`).
  C'est le seul fichier autorisé à lire `Platform.isLinux/isWindows/isMacOS`.
  Aucun `Platform.is…` dans les widgets, les modèles, le shell ou les
  notifiers : ils dépendent du port, jamais de l'OS.
  **Exception** : `lifecycle/linux/proc_fs.dart` choisit entre la lecture FFI
  et `dart:io`, pour que ses tests tournent sur une autre machine.
- **Toujours une implémentation de repli** (`UnsupportedPower`,
  `ManualInputService`, `UnsupportedSoundOutput`) qui échoue *proprement* : l'écran reste utilisable et
  l'action affiche un message traduit. Jamais d'exception silencieuse, jamais
  une fonctionnalité qui disparaît sans explication.
- **Jamais de vrai socket Unix ni de D-Bus dans un test** : sous Windows 11
  24H2, `afunix.sys` fait planter toute la machine (écran bleu `0xD1`). Un
  test passe par un port factice ; s'il lui faut vraiment un socket (IPC
  Sway), il sort avant de le créer quand `Platform.isWindows`. Deux
  garde-fous le vérifient (`test/support/no_unix_sockets.dart`,
  `tool/check.dart`) : ne jamais les retirer ni les contourner.
- **Effets de bord injectés** : runner de process, horloge, accès disque,
  signaux. Un test doit pouvoir vérifier les argv d'une plateforme **depuis
  n'importe quelle machine**, et le chemin d'échec (exit ≠ 0 → exception typée
  → toast) doit être couvert.
- **Erreurs localisées** : un backend lève une exception typée
  (`PowerExecutionException`) ; la couche UI la présente via `AppStrings`
  (`_strings.labelled('…', error)`), pas de `stderr` brut sans libellé.
- **Pas de shell** : argv fixe, jamais une commande concaténée avec une valeur
  de configuration ou une entrée utilisateur.
- **Extraction en package** dès que le contrat grossit ou exige du
  natif/FFI (comme `launcher_input_linux`) : `packages/launcher_<domaine>`
  déclaré dans le `workspace:`, importé par son API publique et documenté dans
  `docs/monorepo.md`. Sinon, rester dans l'application.
- **Dette assumée = dette écrite** : un backend non validé sur sa cible part
  dans `TODO.md` (§ *à valider sur la cible*), pas dans un commentaire
  optimiste.

### Checklist — ajouter une plateforme

1. Une implémentation du contrat : `<os>_<capacité>.dart` (ou un package si
   elle a besoin de natif).
2. Une branche dans le provider de sélection, l'implémentation de repli restant
   en dernier.
3. Un test des argv + du chemin d'échec, avec un runner factice, et un test que
   les erreurs techniques arrivent traduites dans le type du contrat.
4. `README.md` et `README.fr.md` (plateformes supportées, dépendances système, dépannage) et
   `docs/monorepo.md` si un package apparaît.
5. `TODO.md` pour ce qui reste à valider sur la cible (matériel,
   permissions).

## Règles de code

### Contexte & stack verrouillée

Launcher **controller-first** (style Nintendo Switch Home) pour **Linux (Sway / Gamescope / Bazzite sur Legion Go)** avec menu **Guide résident** (`ViewCollection` sur moteur partagé, Flutter 3.47+ / Dart 3.9+) isolant les entrées et mettant en pause les apps locales compatibles.

**Workspace (`packages/`)** :
- `launcher_ui` : thème, motion, polices `Plus Jakarta Sans` / `JetBrains Mono`, icônes `Lucide` et widgets présentationnels purs.
- `launcher_input` : contrats abstraits d'entrées manette.
- `launcher_input_linux` / `launcher_input_windows` / `launcher_input_inputplumber` : implémentations d'entrées par plateforme/backend.
- `launcher_gamescope` : intégration Gamescope.
- `launcher_linux_ffi` : bindings natifs Linux FFI.
- `launcher_daemon_client` : client IPC Dart pur du mini-OSD `switch-launcherd`.
- `launcher_system_core` : primitives système Dart pur (`CommandRunner`, `ProgramProbe`, `SysfsFs`, `DBusHub`, `watchState`).
- `launcher_audio` : audio Dart pur (`PipeWireCli`, `AudioRoutePort`, `SoundOutputPort`, `SoundSynth`, `SoundMixer`).
- `launcher_bluetooth` : Bluetooth Dart pur (`BluetoothPort`, `BluezSource`).
- `launcher_network` : réseau Dart pur (`NetworkPort`, `WifiPort`, `WifiRecoveryPort`, `WireGuardPort`, `ConnectivityPort`, `PhoneImportPort`).
- `launcher_hardware` : backends matériels Linux Dart pur (`BatteryPort`, `ChargeLimitPort`, `PanelSavingPort`, `ControllerBatteryPort`, `FanControlPort`, `EppPort`, `LedPort`, `RumblePort`, `SystemMonitorPort`, `CpuTopologyPort`, `StoragePort`, `ApuPowerPort`, `CpuFreqPort`, `GpuClockRangePort`, `BacklightReader`).

**Packages racine déjà disponibles (ne pas dupliquer)** : `flutter_riverpod` ^3.0.0 (pur, sans codegen), `go_router` ^18.0.1, `material_ui` ^1.2.0, `dbus`, `toml`, `path`, `crypto`, `logging` (`lib/src/shared/logging/`), `fake_async` (tests).
**Interdit** d'ajouter une dépendance (`freezed`, `equatable`, `logger`, `dio`, etc.) sans validation explicite.

### Vérifier et réutiliser avant de coder

Avant toute création (widget, provider, service, utilitaire, modèle) :
1. Vérifier `packages/launcher_ui` et `material_ui` pour les widgets, tokens, animations et styles (`Plus Jakarta Sans`, `JetBrains Mono`, `LucideIcons`).
2. Vérifier `lib/src/shared/` (dont `logging/`) et les services/caches existants (ex : cache d'artwork content-addressed via `crypto`).
3. Vérifier si la responsabilité appartient à un package du workspace plutôt qu'à l'app racine.
4. Si l'existant couvre le besoin à 80 %, le généraliser proprement au lieu de dupliquer.

### Frontières du workspace & cross-platform

Complète § Portabilité (contrats `*Port`, sélection dans `providers/`).

- **`launcher_ui` est purement présentationnel** : aucune dépendance à Riverpod, `go_router`, `dbus`, `dart:io` ou `dart:ffi`. Les widgets qui affichent une image reçoivent un `ImageProvider` ; l’application le construit (`lib/src/shared/assets/asset_path.dart`).
- **`launcher_input` reste abstrait** : aucun import des implémentations Linux/Windows/InputPlumber/FFI.
- **Zéro appel OS dans l'UI** : pas de `dart:io`, `dart:ffi`, `dbus` ou commande système dans un widget. Tout passe par un service injecté derrière une interface.
- **Compatibilité multi-plateforme** : ne pas casser le build Windows (`launcher_input_windows`) avec des imports Linux/FFI hors des packages dédiés.
- **Sway / Gamescope / Desktop dev** : ne jamais supposer X11 ni la présence permanente de Gamescope, InputPlumber ou d'un matériel Legion Go.
- Utiliser `package:path` pour tous les chemins (jamais de concaténation `'$a/$b'`).
- **Sens des dépendances** : `config/`, `domain/`, `shared/`, `lifecycle/`, `i18n/`, `gamescope/` et `sway/` n'importent jamais `features/`, `app/` ni `providers/` ; un type partagé va dans `lib/src/domain/` (`test/layer_deps_test.dart`).

### Riverpod 3, DI, immutabilité & états propres

**Riverpod & `setState`**
- **Riverpod obligatoire** pour tout état métier, matériel, asynchrone, status bar, Guide ou partagé.
- Utiliser uniquement les APIs Riverpod 3 (`Notifier`, `AsyncNotifier`, `StreamProvider`, `Provider`) — jamais `StateProvider` ni `StateNotifier` (`legacy.dart`).
- `setState` est **strictement réservé** aux mini-widgets feuilles sans descendant dépendant (état purement visuel/éphémère).
- Cibler les rebuilds avec `ref.watch(p.select((s) => s.field))`. Utiliser `ref.read` dans tous les callbacks.
- Après tout `await` dans un `Notifier`/`AsyncNotifier`, vérifier `if (!ref.mounted) return;` avant de modifier `state`.

**Injection de dépendance (DI)**
- Tous les services (matériel, InputPlumber, Gamescope, D-Bus, FFI, TOML, cache artwork, pause processus) sont fournis via des `Provider` typés par leur interface abstraite.
- **Interdit** d'instancier un service concret dans un widget ou un Notifier. Tout doit être overridable via `ProviderScope(overrides: [...])`.

**Objets d'état explicites (zéro booléen ambigu)**
- **Interdit** d'empiler des booléens (`isLoading`, `hasError`, `isPaused`, `isSupported`) créant des états impossibles.
- **Obligatoire** : modéliser les états par `sealed class` Dart 3 (ou `AsyncValue`) consommée par `switch` exhaustif.
- Avec l'auto-retry de Riverpod 3, un matériel absent/non supporté doit retourner un état typé (`Unsupported`) plutôt que de lever une exception à répétition.

**Immutabilité stricte (Dart 3 natif)**
- Tous les modèles, configs TOML parsées et états sont `@immutable`, champs `final`, constructeurs `const` dès que possible.
- Implémenter `operator ==` et `hashCode` sur les états custom (et `copyWith` uniquement sur les modèles mutables logiquement). **Attention aux collections** : ne jamais comparer deux `List`/`Map`/`Set` avec `==` ; utiliser `listEquals`/`mapEquals`/`setEquals` + `Object.hashAll` (ou comparaison élémentaire dans les packages pur Dart).
- Ne jamais muter une collection en place dans un état : exposer des collections immuables (`List.unmodifiable` / `Map.unmodifiable`) ou recréer par copie.

### Guide (`ViewCollection`), matériel, FFI & performance

**Multi-vues (`ViewCollection`) & navigation (`go_router`)**
- Le moteur peut exécuter plusieurs `FlutterView` simultanément (Home + Guide) : ne jamais supposer une fenêtre unique ni un focus global partagé sans distinction de vue.
- **Isolation d'entrées & pause d'apps** : garantir la restauration du routage d'entrées et la reprise des processus mis en pause (`try / finally` + `ref.onDispose`) même en cas d'erreur.
- Utiliser `go_router` pour la navigation d'écrans (pas de `Navigator.push` concurrent) et garder le bouton retour manette (B) cohérent avec la pile de routes / fermeture du Guide.

**Pilotage matériel & FFI**
- **Zéro I/O ou FFI synchrone sur l'isolate UI** : interdire `Process.runSync`, `File.readAsStringSync` et appels FFI bloquants pouvant provoquer des drops en 60–144 FPS. **Exceptions**, à ne pas étendre :
  - `shared/logging/log_sink.dart` écrit chaque ligne de façon synchrone, pour que la dernière survive à un `SIGKILL` ;
  - `lifecycle/linux/proc_fs.dart` et `app_cgroups.dart` lisent `/proc` et les cgroups, et gèlent un groupe, de façon synchrone : fichiers du noyau, sans disque, dont l'ordre compte pour la pause et la fermeture. Une lecture répétée pendant l'affichage (consommation du jeu) reste asynchrone.
- **Bornage systématique** : valider et clamper toute valeur avant écriture matérielle/FFI (TDP, luminosité, volume, RGB, rafraîchissement), qu'elle vienne de l'UI ou du TOML.
- **Debounce / throttle** : tout réglage continu à la manette doit débouncer/throttler les appels D-Bus/FFI/`Process`, avec retour visuel immédiat puis réconciliation avec l'état réel de l'OS.
- **Source de vérité OS** : privilégier les signaux D-Bus ; limiter le polling de la barre d'état aux widgets visibles et le couper en arrière-plan / jeu actif.
- **Mémoire & ressources** : dans `launcher_linux_ffi`, libérer toute allocation native en `try / finally` (`Arena`/`calloc.free`) et vérifier `nullptr`/`errno`. Fermer les clients D-Bus, timers et `StreamSubscription` dans `ref.onDispose`.

**UX manette, config, assets & logs**
- **Controller-first** : réutiliser le pipeline `launcher_input` / focus existant. Tout élément interactif doit être navigable à la manette (le tactile reste un bonus, jamais l'unique moyen).
- **Config TOML** : résolue depuis `~/.config/switch-launcher/` (respecter `XDG_CONFIG_HOME` via le résolveur existant, `ConfigLoader`). Un TOML absent ou malformé ne doit **jamais** faire crasher le kiosk : appliquer des valeurs par défaut sûres et logger.
- **Assets & RAM** : placeholders sous `assets/icons/`, jaquettes toujours décodées avec `cacheWidth` ou `cacheHeight`, `const` partout, animations suspendues quand la fenêtre perd le focus.
- **Logs** : utiliser exclusivement `logging` via `lib/src/shared/logging/`. **Zéro `print()` / `debugPrint()`**, zéro `catch (e) {}` vide, zéro `dynamic` (hors décodage brut immédiatement typé), zéro `// ignore:` sans justification.

### Tests & validation (Pub workspace)

- **Temps virtuel obligatoire** : utiliser `fake_async` pour tout test de polling (status bar), debounce matériel ou timer — aucun `Future.delayed` réel.
- Mocker tous les backends OS/D-Bus/FFI/InputPlumber/Gamescope/TOML via overrides Riverpod ; tester les états `Unsupported`/`Failure`, le cleanup `onDispose` et le focus manette.
- **Avant de conclure**, exécuter sur la racine **et chaque package modifié dans `packages/`** (`dart run tool/check.dart` enchaîne le tout, format en lecture seule) :
  1. `dart format .`
  2. `flutter analyze` (ou `dart analyze` pour les packages pur Dart) → **0 erreur, 0 warning**.
  3. `flutter test` à la racine et dans les packages Flutter modifiés ; `dart test` dans les packages pur Dart modifiés.
  4. Si `native/` change : les tests ctest, par `dart run tool/check.dart`, sans étape C++ sautée.
- **Règles d'analyse** : `analysis_options.yaml` à la racine vaut pour tout le workspace. Les packages FFI (`launcher_linux_ffi`, `launcher_gamescope`, `launcher_input_windows`) l'incluent et n'y lèvent que les règles de nommage C et de signatures bas niveau.

## Git & workflow

- Remote `origin` : `github.com:Thomas-Sohier/launcher` (ne pousser que sur
  demande, sauf par `tool/release.dart`, voir ci-dessous).
- **Rester sur `main` en permanence**, sauf indication contraire explicite.
- Mono-dév, usage perso : commits directs sur `main`.
- **Messages de commit conventionnels et lisibles** (`feat(réseau): …`,
  `fix: …`) : leur sujet devient le changelog que le launcher affiche.

## Versions et releases

Tout passe par `dart run tool/release.dart [auto|patch|minor|major|beta]`
(pas de CI distante). Jamais de tag, de `gh release` ni de changement de
version à la main.

- L'IA peut décider et publier **seule** une version *patch*, *mineure* ou
  *bêta*, une fois le travail commité et validé.
- Une **majeure** (le passage à 1.0.0 compris) ne se fait que si
  l'utilisateur la demande explicitement. `--confirm-major` ne doit **jamais**
  être passé autrement.
- En dehors de cet outil, pousser reste sur demande.
- `auto` : `feat` → mineure ; `fix`, `perf`, `refactor` → patch ; sinon rien.
  Rupture (`!`, `BREAKING CHANGE`) : mineure en 0.x, décision de
  l'utilisateur à partir de 1.0.0.
- Les releases sont signées : `SWITCH_LAUNCHER_SIGNING_KEY` ou `--signing-key`
  (README § *Publier une release*). La clé privée ne va jamais dans le dépôt.
- `--dry-run` d'abord en cas de doute ; `--resume vX.Y.Z` termine une release
  interrompue. `--force` et `--no-verify` ne sont jamais utilisés.
