# Organisation de l'interface

L'interface est rangée par fonctionnalité. Les widgets ne définissent ni enums de navigation ni modèles d'état. Les imports de modèles sont explicites ; les fichiers de widgets ne les réexportent pas.

```text
lib/src/
  app/
    router.dart                    configuration GoRouter
    routes/route_containers.dart   exports des conteneurs utilisés par le routeur
    input/                         NavigationInputRegion (clavier Flutter → NavKey)
    shell/
      shell_controller.dart        abonnements, choix de la surface, routes
      shell_mode.dart              mode home/settings/controllers
      input/                       une classe par surface : HomeInput, OverlayInput,
                                   SettingsInput/ControllersInput, modales
  features/
    home/
      models/                     FocusState (session conservée comprise), FocusRegion, DockAction
      application/                focus_provider.dart et sélecteurs
      presentation/
        home_container.dart       adaptateur Riverpod de la route
        home_screen.dart          composition de présentation
        widgets/                  dock, carrousel, indicateur, barre d'état
    network/
      models/                     NetworkStatus (filaire, Wi-Fi, hors ligne, inconnu)
      application/                network_port.dart, linux_network.dart
    overlay/
      models/                     OverlayChoice
      application/                overlay_provider.dart
      presentation/               PauseOverlay et OverlayMenu
    options/
      models/                     OptionsRow, OptionsMenuState
      application/                options_menu_provider.dart
      presentation/               OptionsMenu (liste et panneau Informations)
    session_switch/
      models/                     SessionSwitchChoice, SessionSwitchState
      application/                session_switch_provider.dart
      presentation/               SessionSwitchDialog (« Fermer le logiciel ? »)
    power/
      models/                     PowerAction, PowerMenuState
      application/                power_menu_provider.dart, power_port.dart
      application/                linux_power.dart, windows_power.dart, macos_power.dart
      presentation/               PowerMenu
    settings/
      models/                     état de navigation, valeurs, actions et schéma
      application/                settings_providers.dart, settings_actions.dart
      presentation/               SettingsContainer et SettingsPage
    audio/
      models/                     SoundEffect
      application/                synthèse, mixeur, SoundEffects (worker isolate),
                                  sound_output_port.dart, linux_sound_output.dart
    catalog/
      models/                     contrats CatalogNode/Application/Folder/Section
      application/                organisation en dossiers, agrégation sectionsProvider
  shared/
    assets/                       résolution des chemins d'images
    layout/                       ResponsiveMetrics
    modal/                        modalProvider : l'emplacement unique des modales
    scope/                        LauncherScope : thème, traductions, dossier d'assets, taille de l'interface
    theme/                        LauncherTheme
    notifications/                toast_provider.dart (Toast + sévérité), toast_layer.dart
    widgets/                      FocusFrame (cadre de focus pulsé), aides boutons
  providers/                      injection : services et sélection des backends
                                  (input, power, audio, game library,
                                  network, controller battery)
```

Les modales (Power, Options, « Fermer le logiciel ? », confirmation de
*Redémarrer* / *Éteindre*) partagent un seul emplacement, `modalProvider`
(`shared/modal/`) — la confirmation remplace le menu Power, elle ne s'empile
pas dessus. Chacune a son type d'état dans ses `models/` (`PowerMenuState`,
`OptionsMenuState`, `SessionSwitchState`, `PowerConfirmState`, tous
`LauncherModal`) avec ses transitions pures (`moved`, `copyWith`), et un
provider dérivé en lecture seule dans `application/` (`powerMenuProvider`…) que
regarde son widget, monté en `Positioned.fill` au-dessus de l'accueil. Ouvrir
une modale remplace la précédente : « une seule modale à la fois » est garanti
par construction, sans liste de `hide()` à tenir à jour. Le menu Guide n'est
pas dans cet emplacement : c'est la surface sous laquelle une modale peut
s'ouvrir. Ouvrir le Guide referme la modale, alors que la ligne *Alimentation*
du Guide ouvre le menu Power **au-dessus** du Guide (la même composition
`PauseOverlay` / surface Guide porte les deux widgets), pour qu'une session
pausée garde son overlay. Le menu Options
n'agit jamais sur le cycle de vie par lui-même : le retrait d'une tuile passe
par `SettingsActions` (persistance `hidden_entries`), la fermeture par
`AppController.closeActive()`. Les effets système
restent derrière un port injecté — `PowerPort`, sélectionné par
`powerPortProvider` — pour que les tests n'éteignent jamais la machine et
qu'une nouvelle plateforme n'ajoute qu'un fichier `<os>_power.dart` plus une
branche (voir `AGENTS.md` §Portabilité).

Le retour au lancement n'est pas une modale non plus : `LaunchNotice`
(`features/home/presentation/widgets/`) regarde `lifecycleSnapshotProvider` et
ne s'affiche que pendant `LifecycleState.starting`, c'est-à-dire exactement
tant que l'accueil est figé par `AppController` (`navigate` ignore les touches
tant que `state.isActive`). Il ne porte pas d'état : l'état est la FSM.

Les lignes *Applications installées* de *Paramètres › Jeux* sont des bascules
ordinaires du schéma (`settings_schema.dart`), sans vue dédiée.

Le panneau *Dossiers de jeux* de *Paramètres › Jeux* n'est pas dans cet
emplacement : comme l'apprentissage du Guide et l'appairage, il est propre à la
page Paramètres et dessiné dans son panneau de contenu. Son état
(`GameFoldersPanel` : liste des dossiers ou navigateur, `features/games/models/`)
vit dans `gameFoldersPanelProvider` ; `SettingsInput` lui donne toutes les
touches tant qu'il est ouvert (`GameFoldersInput`), et l'ajout/retrait d'un
dossier passe par `SettingsActions` (persistance `game_folders`). Lister les
disques et les sous-dossiers, reconnaître un jeu (binaire ELF, `.exe`, `.app`
selon la plateforme) et savoir comment le lancer reste derrière
`GameLibraryPort`, sélectionné par `gameLibraryPortProvider`.

La catégorie *À propos* est en lecture seule : ses lignes n'ont ni action ni
pas-à-pas, mais elle est `browsable` dans le schéma (`CatDef.browsable`) :
chaque ligne prend quand même le focus, pour que la manette fasse défiler une
page plus haute que l'écran ; **A** n'y joue que le son de butée. Ce qu'elle
affiche vient de `SystemInfoPort` (sélection dans `system_providers.dart`,
`systemInfoProvider` : une lecture par session) sauf la taille de l'écran, que
`SettingsContainer` passe au `SettingsView` (`withScreenSize`, pixels physiques
via `MediaQuery`) : seule la fenêtre sait sur quel écran elle est dessinée.

Le même panneau sert au choix de l'image de profil (*Paramètres › Profil ›
Choisir une image…*), en mode `FolderPicker.avatar` : le navigateur liste alors
les images du dossier avant ses sous-dossiers, sans ligne « Utiliser ce
dossier », et **A** sur une image rend son chemin à `SettingsActions`
(`avatar`). Le panneau ne fait que naviguer et rendre la ligne choisie ; c'est
l'appelant qui persiste.

Les rappels **B** / **A** d'une modale sont dans son panneau
(`ModalHintFooter`, `shared/widgets/controller_hints.dart`), séparés de la
liste par un filet : posés dessous, ils croisaient les pastilles du dock dans
la composition de repli.

Le toast est le seul état global d'affichage qui survit à un changement de
page : `ToastLayer` (`shared/notifications/toast_layer.dart`) est monté dans la
pile de `_ShellHost` (`main.dart`), pas dans une route, et regarde
`toastProvider` (`Toast` = message + `ToastSeverity`). Un message en remplace un
autre (un seul à la fois) et se retire tout seul ; la sévérité ne change que la
couleur du liseré et le glyphe, jamais le texte.

## Rendu des tuiles et dossiers

L'accueil a deux vues qui partagent la même tuile (`widgets/catalog_tile.dart`,
`CatalogTile` + `SelectedTitle`) : `tile_row.dart` pour la rangée console, et
`tile_grid.dart` pour un dossier ouvert — trois rangées de tuiles plus petites,
sans dock (`HomeScreen` le retire, `FocusNotifier.down` s'arrête à la dernière
rangée), dont le nombre de colonnes vient de la largeur utile
(`ResponsiveMetrics.fitGrid`) et dont la largeur s'étire pour la remplir
(`gridTileWidth`), défilant par rangées. Le basculement se fait dans
`HomeContainer._FocusedTiles` d'après `FocusState.isFolderOpen` ; la grille
publie sa longueur de rangée (`ResponsiveMetrics.gridColumns`) au notifier via
`FocusNotifier.setTilesPerRow` après la frame, pour que `↑`/`↓` déplacent d'une
rangée sans que l'état de navigation connaisse l'écran. Le fil d'Ariane du pied
de page vient de `FocusState.breadcrumb` (nom de section + titres des dossiers
ouverts).

L'ordre des tuiles est décidé en amont, dans `sectionsProvider` : tri par
dernier lancement (sauf `Settings.homeOrder == HomeOrder.config`, où les
rangées, dossiers et favoris reçoivent un historique vide) et coupure à
`Settings.homeRowLimit` avec la tuile *Tous les logiciels*
(`catalog/application/catalog_order.dart`). Cette tuile est un dossier comme
les autres (`AllSoftwareFolder`) : ouverture, grille, retour et fil d'Ariane
n'ont rien de particulier ; seul `CatalogTile` la dessine avec un glyphe au
lieu de l'aperçu 2×2. Ses enfants suivent `byRecency`. Dans cette grille,
`HomeInput` détourne L/R vers `FocusNotifier.cycleLibraryFilter` : le filtre
(`LibraryFilter`, `catalog/models/library_filter.dart`, seul endroit qui dit
qui appartient à quoi) est un état éphémère de `FocusState`, remis à *Tout* à
chaque ouverture ou fermeture de dossier, et `currentEntries` l'applique ; le
pied de page affiche « ‹ nom · nombre › ». L'historique (`launch_history.dart`) est alimenté par
`ShellController` depuis le flux du contrôleur de cycle de vie, pas par un
`ref.listen` : un provider que plus aucun widget n'écoute est mis en pause
par Riverpod, et un lancement passerait inaperçu. Chaque entrée garde l'id, le
titre affiché et l'instant du démarrage (`LaunchRecord`), ce qui donne deux
vues : `launchOrderProvider` (les ids, pour l'ordre des rangées) et
`lastLaunchProvider` (la dernière entrée, reprise par `LastLaunchLine` dans la
bande vide sous la rangée). La bande n'existe que si `HomeScreen` lui laisse
trois lignes de texte : `bandBuilder` est un emplacement, pas un drawer.

## Où ajouter du code

- **Une enum ou une valeur d'état** : `models/` de sa fonctionnalité. Un fichier dédié pour chaque enum. Les modèles n'importent pas les widgets. Le schéma des réglages contient les libellés et icônes d'affichage ; il dépend donc de Flutter mais ne contient aucun widget.
- **Une intention de navigation ou une action métier** : `application/` de la fonctionnalité. Les abonnements aux services passent par les providers d'injection existants.
- **Une touche sur une surface** : la classe de cette surface dans `app/shell/input/` (`HomeInput`, `OverlayInput`, `PowerMenuInput`…), qui traduit la touche en intentions et joue le son. `ShellController.navigate` ne fait que choisir la surface — modale de l'emplacement, puis Guide, puis route courante — et une nouvelle modale ajoute une classe et un `case` dans ce `switch`.
- **Un écran ou un composant** : `presentation/`. Les composants de l'accueil sont dans `widgets/` ; un petit helper privé utilisé par un seul composant peut rester dans le même fichier pour éviter une dispersion inutile.
- **Une adaptation Riverpod de route** : le fichier `*_container.dart`. Les abonnements fréquents restent proches des zones qui changent, pour préserver les optimisations de rebuild. Le container monte aussi `LauncherScopeHost` : sous lui, thème, traductions, dossier d'assets et taille de l'interface (`uiScale`) se lisent par `context.launcher` (`shared/scope/launcher_scope.dart`) au lieu de descendre de constructeur en constructeur. Chaque écran calcule son unité d'après la hauteur disponible (`ResponsiveMetrics.scale`, `settings.scaleForHeight`, `overlay.scaleFor`) puis la multiplie par `uiScale` : aucune taille en pixels fixes, la police vient de `LauncherTheme.fontFamily` (Nunito embarquée). La vue Guide (`GuideWindowContent`) monte le même hôte. Les tests d'un widget isolé l'entourent d'un `LauncherScope`.
- **Une ressource réellement partagée** : `shared/`, avec un dossier nommé d'après sa responsabilité. Ne pas y déplacer un composant utilisé par un seul écran.

Le fichier `settings_model.dart` est un point d'entrée des modèles des réglages : il exporte `settings_nav_state.dart`, `settings_view.dart`, `settings_row_action.dart` et `settings_schema.dart`. Les définitions sont dans ces fichiers dédiés. `focus_state.dart` exporte les deux enums nécessaires à ses consommateurs. Les exports sont réservés aux APIs de modèles et au point d'entrée du routeur, pas aux vues.

Les services Linux et les packages d'entrée conservent leur structure décrite dans [monorepo.md](monorepo.md). Cette réorganisation n'ajoute pas de dépendance des packages vers l'UI. L'agrégation `sectionsProvider` appartient à `features/catalog/` ; `config/` ne fournit que la configuration locale.

Validation depuis la racine : `dart run tool/check.dart`. Les captures existantes restent opt-in avec `--goldens`. Les compteurs `BuildCounter`/`ServiceCallCounter` caractérisent les invalidations dans les tests, sans promettre un coût de rendu.

## Navigation clavier

Le `NavigationInputRegion` de l'application (`lib/src/app/input/`) adapte les touches reçues par Flutter vers `ShellController.navigate`, également utilisé par le gamepad. Le package `launcher_input` ne contient que les contrats et la logique Dart pure. Le widget est monté autour des routes et fonctionne lorsque la fenêtre du launcher a le focus.

| Touches | Action |
|---|---|
| Flèches | Déplacer la sélection |
| Entrée, Entrée pavé numérique, Espace | Confirmer |
| Échap, Retour arrière | Retour / annuler ; reprendre dans l'overlay |
| X, Y | Boutons X et Y du gamepad (menu Options de la tuile / favoris) |
| Page précédente / Page suivante | Section ou catégorie précédente / suivante |

Les flèches acceptent la répétition du clavier. Confirmer et revenir agissent uniquement au premier appui. Les combinaisons Ctrl, Alt ou Meta et les champs de texte gardent leurs touches. Échap sur l'accueil conserve le comportement du bouton B du gamepad, sans quitter le launcher. La capture globale du Guide pour une application Linux au premier plan reste gérée par evdev.

## Tactile

Le tactile ne crée aucune intention : il passe par le shell comme une touche.
`shared/touch/touch_input.dart` définit `TouchTarget` (`TouchKey` : un bouton
dessiné ou un geste ; `TouchItem` : un élément d'une `TouchArea`, son index ou,
pour une modale ou le Guide, sa valeur de modèle : `PowerAction`,
`OverlayChoice`…), le widget `Touchable` et `SwipeToNavigate` (un pas du D-pad
par largeur d'élément). `TouchInput` est monté par `_ShellHost` (`main.dart`)
et par la vue Guide (`GuideWindowContent`), branché sur
`ShellController.touch` : un premier appui sélectionne (méthodes `select…` des
notifiers, nouvel état de la modale), un appui sur la sélection rejoue
`navigate(NavKey.a)`, avec les mêmes garde-fous que les touches. La rangée et
la grille calculent elles-mêmes la tuile sous le doigt : leurs tuiles bougent
sous une transformation et sortent des bornes du `Stack`, où le test de
contact ne les trouverait plus. Sans `TouchInput` au-dessus, `Touchable` rend
son enfant tel quel : les tests de widgets et les goldens ne changent pas.

## Focus et sons

Tout élément sélectionnable porte `FocusFrame` (`shared/widgets/focus_frame.dart`) : contour cyan dessiné hors de l'élément, pulsation lente et léger rebond à l'arrivée du focus. La pulsation dure `FocusFrameTokens.pulsePasses` demi-respirations (≈ 5 s) puis se pose sur la couleur d'accent : un écran au repos ne demande plus aucune image (`test/focus_frame_test.dart`). Le cadre a sa propre `RepaintBoundary`, son animation ne redessine que le contour. La pulsation se fige aussi quand `MediaQuery.disableAnimations` est actif, ce que les tests utilisant `pumpAndSettle` activent via `FakeAccessibilityFeatures(disableAnimations: true)`.

Les sons sont déclenchés par les classes de surface (`app/shell/input/`) selon le résultat de l'intention : les méthodes de navigation renvoient `true` si le curseur a bougé (tic) et `false` en butée. `soundEffectsProvider` fournit par défaut une instance jamais démarrée, donc muette ; seul `main()` démarre le worker et surcharge le provider. Les tests restent ainsi silencieux sans configuration. Le worker écrit dans un `SoundOutputPort` (ALSA sur Linux via `LinuxSoundOutput`, repli muet ailleurs), choisi par `platformSoundOutput()` dans `providers/audio_providers.dart`.

## Réglages numériques

Une ligne de Paramètres porte soit une action (`SettingsRowAction`, exécutée
par **A**), soit un `RowStepper` (bornes, lecture et écriture dans
`Settings`). Sur un stepper, **A** passe `SettingsNavState.editValue` à la
valeur enregistrée : tant qu'elle est non nulle, `SettingsInput` route ←/→
(±1) et L/R (±10) vers `SettingsNavNotifier.adjust`, et les déplacements du
notifier sont bloqués. **A** appelle `SettingsActions.saveStepper` (rien
n'est écrit si la valeur n'a pas changé), **B** abandonne le brouillon. La
ligne affiche le brouillon entre deux chevrons, éteints aux bornes.

## Compositeur

L'UI ne connaît pas Sway : elle lit `appControllerProvider` et
`compositorWarningProvider` (`providers/compositor_providers.dart`), qui choisit
l'implémentation de `CompositorPort` (gamescope si `GAMESCOPE_WAYLAND_DISPLAY` est défini, sinon Sway si une socket IPC est joignable,
sinon `UnsupportedCompositor`). Sous gamescope, `GamescopeCompositor` ne parle qu'au contrat `X11Session` (package `launcher_gamescope`).
