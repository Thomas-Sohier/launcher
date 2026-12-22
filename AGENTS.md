# AGENTS.md — switch_launcher

Launcher d'applis Flutter pour Linux/Sway, réplica de l'écran d'accueil Switch,
piloté manette, avec overlay « Guide » qui met l'appli en cours en pause
(`SIGSTOP`). Projet **perso, mono-développeur**. Cible : PC x86-64 Debian 12,
session kiosk Sway.

> Doc produit complète : `README.md`. Spécification : `docs/SPEC.md`.
> Ce fichier couvre **comment lancer, builder et tester**, plus les règles de
> tenue de la documentation.

## Toolchain

- **Flutter n'est PAS dans le PATH.** Il vit dans `~/flutter`. Préfixer chaque
  session :
  ```bash
  export PATH="$HOME/flutter/bin:$PATH"
  ```
- SDK Dart ≥ 3.6 / Flutter ≥ 3.27 (requis par `Color.withValues()`).
- Le compilateur C (clang/cmake/ninja, via apt) n'est nécessaire que pour le
  **build Linux natif**, pas pour les tests.
- Le dossier `linux/` (runner GTK) est généré, partiellement git-ignoré. S'il
  manque : `flutter create --platforms=linux .` puis réappliquer le patch
  `app_id = fl_launcher` de `docs/linux-runner-patch.md`.

## Commandes courantes

```bash
export PATH="$HOME/flutter/bin:$PATH"

flutter pub get              # dépendances (après clone / changement pubspec)
dart run tool/check.dart     # tout : format + analyze + tests packages + tests app
flutter analyze              # lint seul (analysis_options.yaml, strict-casts)
flutter test                 # tests de logique pure (pas de matériel/Sway)
flutter build linux --release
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
| `home_favorites_1920x1080.png` | accueil, rangée des favoris (Y) |
| `home_all_software_1920x1080.png` | rangée coupée à la limite par défaut (12), tuile « Tous les logiciels » sélectionnée |
| `home_all_software_grid_1920x1080.png` | grille « Tous les logiciels » filtrée (Steam), rappel « R ‹ Steam · 7 › » |
| `home_folders_before_click_1920x1080.png` | accueil, tuiles dossier |
| `home_folder_local_after_click_1920x1080.png` | dossier « PC local » ouvert en grille |
| `status_battery_charging_2560x1600.png`, `status_battery_low_2560x1600.png` | barre d'état avec la batterie de la machine : 64 % en charge (éclair), 11 % en rouge |
| `home_status_bar_1920x1080.png` | barre d'état complète : trois manettes (pleine, en charge, critique), date, horloge, filaire ; batterie la plus basse rappelée dans le pied de page |
| `overlay_1920x1080.png`, `overlay_2560x1600.png` | menu Guide, panneau à gauche : heure et batteries, jaquette, « En pause depuis 12 min · session de 1 h 12 », six actions, rappels B/Y/A |
| `switch_game_1920x1080.png`, `close_game_confirm_1920x1080.png` | depuis le menu Guide : liste des 3 derniers jeux, confirmation « Fermer le jeu » |
| `power_menu_1920x1080.png` | menu Alimentation du dock |
| `quick_menu_2560x1600.png` | menu rapide en jeu, panneau à droite (français) : heure et batteries, luminosité, volume, tuiles radio et capteurs, profil de Prey « Modifié » et sa consommation (« Processeur 23 % du total · Mémoire 4,2 Go »), *Images/s* sélectionnée |
| `quick_menu_advanced_2560x1600.png` | même menu, *Avancé* déplié (TDP sélectionné, GPU, netteté), bloc du haut résumé en une ligne |
| `quick_menu_home_1280x720.png` | menu rapide depuis l'accueil, petit écran : *Profil par défaut*, tuile Wi-Fi sélectionnée |
| `quick_menu_enhancements_1920x1080.png` | menu rapide depuis l'accueil avec deux options ajoutées : *Génération d'images* (×2, sélectionnée) et *Mesures de MAKO* |
| `settings_graphics_1920x1080.png`, `settings_graphics_missing_1920x1080.png` | Paramètres › Graphismes (français) : FSR 4 et MAKO « Détecté », extension Flatpak « Non installé », *Génération d'images* épinglée au menu rapide ; puis FSR 4 « Non configuré » et MAKO « Non installé » |
| `quick_menu_enhancement_blocked_1920x1080.png` | menu rapide sur un jeu Steam : *Génération d'images* grisée, avec la raison |
| `help_bubble_1920x1080.png`, `help_bubble_ui_scale_150_1280x720.png` | bulle d'aide de *Génération d'images*, puis la même à 150 % sur petit écran |
| `system_status_strip_1920x1080.png` | bandeau heure, deux manettes et batterie « 64 % · 2 h 10 » seul sur un panneau |
| `power_confirm_1920x1080.png` | confirmation « Confirmer : Éteindre » (*Annuler* / *Oui, éteindre*) |
| `home_retained_local_1920x1080.png` | session locale conservée, en première tuile « En pause » |
| `session_switch_1920x1080.png` | confirmation « Fermer le logiciel ? » (A sur une autre tuile pendant une session) |
| `keyboard_letters_1920x1080.png`, `keyboard_symbols_1920x1080.png` | clavier virtuel AZERTY par-dessus les Paramètres : couche lettres (compteur « 20 / 40 ») et couche symboles avec une longue commande défilée jusqu'au curseur |
| `keyboard_ui_scale_150_1280x720.png`, `keyboard_shift_2560x1600.png` | clavier virtuel à 150 % sur petit écran (vide, **OK** grisé) ; QWERTY, majuscules verrouillées, **OK** visé |
| `settings_*.png`, `controllers_*.png` | Paramètres et Manettes (pastille de batterie par manette quand le pilote la rapporte) |
| `settings_profile_1920x1080.png` | Paramètres › Profil : nom, image de profil (liste des couleurs prédéfinies), entrée « Choisir une image… » |
| `settings_profile_picture_1920x1080.png` | Paramètres › Profil › Choisir une image… : navigateur en mode image (images avant sous-dossiers, pas de « Utiliser ce dossier ») |
| `settings_applications_1920x1080.png`, `settings_applications_empty_1920x1080.png` | Paramètres › Applications : la liste (avec et sans jaquette), puis vide |
| `settings_application_page*.png` | Paramètres › Applications › une application : haut, « Bouton Guide » en cours de réglage, bas, et 150 % en 1280x720 |
| `settings_remove_confirm_1920x1080.png` | confirmation « Retirer » une application |
| `settings_appearance_1920x1080.png` | Paramètres › Accueil, ligne « Ordre des tuiles » sélectionnée |
| `settings_appearance_accent_1920x1080.png` | Paramètres › Affichage, « Couleur d'accentuation » sélectionnée : pastille + chevrons `‹ Cyan ›`, interrupteur « Animations » en bas de catégorie |
| `settings_accent_editing_1920x1080.png` | Paramètres › Affichage, « Couleur d'accentuation » en cours de réglage : pastille violette et `‹ Purple ›` sur le cyan enregistré, rappels ←/→, A, B sans L/R |
| `settings_appearance_volume_1920x1080.png` | Paramètres › Audio, « Volume » sélectionné : barre de niveau, pourcentage, chevrons |
| `settings_screen_off_1920x1080.png` | Paramètres › Affichage, « Extinction de l'écran » sélectionnée (session gamescope dédiée seulement) |
| `settings_status_bar_1920x1080.png` | Paramètres › Accueil, section « Barre d'état », ligne « Horloge » sélectionnée |
| `settings_row_limit_1920x1080.png` | Paramètres › Accueil, « Tuiles par rangée » en cours de réglage (chevrons, rappels ←/→, L/R, A, B) |
| `settings_ui_scale_1920x1080.png` | Paramètres › Affichage, « Taille de l'interface » en cours de réglage (125 %, rappels L/R ±25 %) |
| `home_ui_scale_150_1280x720.png`, `settings_ui_scale_150_1280x720.png` | accueil (date à gauche) et Paramètres à 150 % sur un petit écran |
| `settings_games_1920x1080.png`, `settings_game_folders_1920x1080.png`, `settings_game_folder_browser_1920x1080.png` | Paramètres › Bibliothèque : catégorie, sous-page des dossiers de jeux, navigateur |
| `settings_about_1920x1080.png` | Paramètres › À propos : machine, système, noyau, démarré depuis, disque, affichage, adresse IP (catégorie en lecture seule) |

Pour écouter les effets sonores (synthétisés, joués via ALSA) :
`dart run tool/play_sounds.dart` ; `--wav build/sounds` les exporte en WAV.

**Workflow de revue visuelle pour l'agent** : lancer la commande ci-dessus,
puis lire les PNG de `test/goldens/` pour regarder le rendu. C'est la façon de
valider un changement d'UI sans la cible.

> Note : `test/failures/` est produit par un golden strict qui a échoué ; on
> peut l'ignorer / le nettoyer, ce n'est pas une source de vérité.

## Lancer sur la cible (résumé)

Déploiement via `./deploy/install.sh {build|binary|system|user|all}`. Détails,
manette xpadneo, session kiosk et dépannage SSH : voir `README.md` §Installation et
§Dépannage rapide.

**Legion Go (Bazzite / gamescope)** : build sur le serveur, déploiement,
lancement d'un essai, contrôle et restauration de l'état de la console →
**`docs/legion_go_runbook.md`**. Le lire avant toute action sur la console,
et le compléter dès qu'une commande ou un piège nouveau apparaît. Les bugs
constatés et pas encore corrigés vont dans **`BUGS.md`**.

## Documentation — règle permanente

**Toute modification fonctionnelle met à jour la doc dans le même changement.**
Pas de « je documenterai après » : une doc périmée est un bug.

- **`README.md` toujours à jour** : répercuter le changement dans les sections
  concernées (`Ce que vous pouvez faire`, `Contrôles`, `Installation`,
  `Configuration`, `Dépannage rapide`, `Développement & tests`,
  `Documentation`). Si le comportement change, la ligne du README change.
- **`TODO.md` si la tâche y figure** : cocher la case (`- [x]`) ou mettre
  l'entrée à jour quand la tâche est traitée. Ajouter au `TODO.md` les points
  relevés en passant (incohérences, dette, à-valider-sur-la-cible) au lieu de
  les laisser uniquement dans la conversation.
- **Autres docs** : `docs/SPEC.md` (spécification), `docs/ui-architecture.md`,
  `docs/monorepo.md`, `docs/*_PLAN.md` quand le périmètre concerné bouge.
- **Aucun style à la main dans un widget** : texte, couleur, décoration, rayon,
  ombre et espacement viennent de `context.style`
  (`packages/launcher_ui/lib/src/theme/`, détail dans `docs/ui-architecture.md` § Thème). Un besoin non couvert = un
  nouveau rôle dans le thème ; `test/theme_debt_test.dart` le vérifie.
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
4. `README.md` (plateformes supportées, dépendances système, dépannage) et
   `docs/monorepo.md` si un package apparaît.
5. `TODO.md` pour ce qui reste à valider sur la cible (matériel,
   permissions).

## Git & workflow

- Remote `origin` : `github.com:Thomas-Sohier/launcher` (ne pousser que sur
  demande).
- **Rester sur `main` en permanence**, sauf indication contraire explicite.
- Mono-dév, usage perso : commits directs sur `main`.
