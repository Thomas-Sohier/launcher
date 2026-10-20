# Organisation de l'interface

L'interface est rangée par fonctionnalité. Les widgets ne définissent ni enums de navigation ni modèles d'état. Les imports de modèles sont explicites ; les fichiers de widgets ne les réexportent pas.

```text
lib/src/
  app/
    router.dart                    configuration GoRouter
    shell_mode.dart                mode home/settings
    routes/route_containers.dart   exports des conteneurs utilisés par le routeur
  features/
    home/
      models/                     FocusState (session conservée comprise), FocusRegion, DockAction
      application/                focus_provider.dart et sélecteurs
      presentation/
        home_container.dart       adaptateur Riverpod de la route
        home_screen.dart          composition de présentation
        widgets/                  dock, carrousel, indicateur, barre d'état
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
      models/                     PowerAction
      application/                power_menu_provider.dart, power_port.dart
      application/                linux_power.dart, windows_power.dart, macos_power.dart
      presentation/               PowerMenu
    settings/
      models/                     état de navigation, valeurs, actions et schéma
      application/                settings_providers.dart, settings_actions.dart
      presentation/               SettingsContainer et SettingsPage
  audio/                        effets sonores : enum, synthèse, mixeur, worker ALSA
  catalog/                      contrats, sources et agrégation du catalogue
  shared/
    assets/                       résolution des chemins d'images
    layout/                       ResponsiveMetrics
    theme/                        LauncherTheme
    notifications/                toast_provider.dart
    widgets/                      FocusFrame (cadre de focus pulsé), aides boutons
  providers/                      injection : services, backends (input, power, moonlight), shell
```

Les menus modaux (Guide, Power, Options) suivent le même schéma : un notifier
`models` → `application` pour la sélection courante, un widget `presentation`
monté en `Positioned.fill` au-dessus de l'accueil, et le routage des touches
dans `ShellController` avant la hiérarchie home/settings. Un seul modal possède
la surface, le dernier ouvert gagne : ouvrir le menu Guide referme les menus
Power et Options, alors que la ligne *Alimentation* du Guide ouvre le menu Power
**au-dessus** du Guide (la même composition `PauseOverlay` / surface Guide porte
les deux widgets), pour qu'une session pausée garde son overlay. Le menu Options
n'agit jamais sur le cycle de vie par lui-même : le retrait d'une tuile passe
par `SettingsActions` (persistance `hidden_entries`), la fermeture par
`AppController.closeActive()`. Les effets système
restent derrière un port injecté — `PowerPort`, sélectionné par
`powerPortProvider` — pour que les tests n'éteignent jamais la machine et
qu'une nouvelle plateforme n'ajoute qu'un fichier `<os>_power.dart` plus une
branche (voir `AGENTS.md` §Portabilité).

## Rendu des tuiles et dossiers

L'accueil a deux vues qui partagent la même tuile (`widgets/catalog_tile.dart`,
`CatalogTile` + `SelectedTitle`) : `tile_row.dart` pour la rangée console, et
`tile_grid.dart` pour un dossier ouvert — deux rangées de tuiles plus petites,
ancrées à gauche, défilant par rangées. Le basculement se fait dans
`HomeContainer._FocusedTiles` d'après `FocusState.isFolderOpen` ; la grille
publie sa longueur de rangée (`ResponsiveMetrics.gridColumns`) au notifier via
`FocusNotifier.setTilesPerRow` après la frame, pour que `↑`/`↓` déplacent d'une
rangée sans que l'état de navigation connaisse l'écran. Le fil d'Ariane du pied
de page vient de `FocusState.breadcrumb` (nom de section + titres des dossiers
ouverts).

## Où ajouter du code

- **Une enum ou une valeur d'état** : `models/` de sa fonctionnalité. Un fichier dédié pour chaque enum. Les modèles n'importent pas les widgets. Le schéma des réglages contient les libellés et icônes d'affichage ; il dépend donc de Flutter mais ne contient aucun widget.
- **Une intention de navigation ou une action métier** : `application/` de la fonctionnalité. Les abonnements aux services passent par les providers d'injection existants ; le shell ne contient que le routage des intentions.
- **Un écran ou un composant** : `presentation/`. Les composants de l'accueil sont dans `widgets/` ; un petit helper privé utilisé par un seul composant peut rester dans le même fichier pour éviter une dispersion inutile.
- **Une adaptation Riverpod de route** : le fichier `*_container.dart`. Les abonnements fréquents restent proches des zones qui changent, pour préserver les optimisations de rebuild.
- **Une ressource réellement partagée** : `shared/`, avec un dossier nommé d'après sa responsabilité. Ne pas y déplacer un composant utilisé par un seul écran.

Le fichier `settings_model.dart` est un point d'entrée des modèles des réglages : il exporte `settings_nav_state.dart`, `settings_view.dart`, `settings_row_action.dart` et `settings_schema.dart`. Les définitions sont dans ces fichiers dédiés. `focus_state.dart` exporte les deux enums nécessaires à ses consommateurs. Les exports sont réservés aux APIs de modèles et au point d'entrée du routeur, pas aux vues.

Les services Linux et les packages d'entrée conservent leur structure décrite dans [monorepo.md](monorepo.md). Cette réorganisation n'ajoute pas de dépendance des packages vers l'UI. L'agrégation `sectionsProvider` appartient à `catalog/` ; `config/` ne fournit que la configuration locale.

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

## Focus et sons

Tout élément sélectionnable porte `FocusFrame` (`shared/widgets/focus_frame.dart`) : contour cyan dessiné hors de l'élément, pulsation lente et léger rebond à l'arrivée du focus. La pulsation est infinie ; elle se fige quand `MediaQuery.disableAnimations` est actif, ce que les tests utilisant `pumpAndSettle` activent via `FakeAccessibilityFeatures(disableAnimations: true)`.

Les sons sont déclenchés par `ShellController` selon le résultat de l'intention : les méthodes de navigation renvoient `true` si le curseur a bougé (tic) et `false` en butée. `soundEffectsProvider` fournit par défaut une instance jamais démarrée, donc muette ; seul `main()` démarre le worker ALSA et surcharge le provider. Les tests restent ainsi silencieux sans configuration.
