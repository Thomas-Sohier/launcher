# Organisation de l'interface

Pour découvrir le projet, commencer par [guide-developpeur.md](guide-developpeur.md) ;
les comportements attendus sont dans [regles-de-gestion.md](regles-de-gestion.md).

L'interface est rangée par fonctionnalité. Les widgets ne définissent ni enums de navigation ni modèles d'état. Les imports de modèles sont explicites ; les fichiers de widgets ne les réexportent pas.

```text
lib/src/
  app/
    router.dart                    configuration GoRouter
    routes/route_containers.dart   exports des conteneurs utilisés par le routeur
    input/                         NavigationInputRegion (clavier Flutter → NavKey,
                                   ou texte saisi quand le clavier virtuel est ouvert)
    launcher_scope_host.dart       LauncherScopeHost, LauncherRouteScaffold
    freeze_when_hidden.dart        FreezeWhenHidden
    toast_layer.dart               message éphémère
    level_osd_layer.dart           indicateur de volume / luminosité
    shell/
      shell_controller.dart        abonnements, choix de la surface, routes
      session_follower.dart        historique et profil de performance suivis sur le cycle de vie
      shell_mode.dart              mode home/settings/controllers
      input/                       une classe par surface : HomeInput, OverlayInput,
                                   SettingsInput/ControllersInput, modales ;
                                   TouchRouter (tactile), TextEntryInput (clavier virtuel)
  features/
    home/
      models/                     FocusState (session conservée comprise), FocusRegion, DockAction,
                                  HomeLayout et StatusBarPrefs (réglages lus par l'accueil)
      application/                focus_provider.dart et sélecteurs
      presentation/
        home_container.dart       adaptateur Riverpod de la route
        home_screen.dart          composition de présentation
        widgets/                  dock, carrousel, indicateur, barre d'état
    network/
      models/                     NetworkStatus (filaire, Wi-Fi, hors ligne, inconnu),
                                  WifiState, WireGuardState
      application/                network_port.dart, linux_network.dart ; wifi_port.dart,
                                  wireguard_port.dart et leurs implémentations
                                  NetworkManager ; phone_import_port.dart,
                                  http_phone_import.dart, phone_import_page.dart,
                                  wireguard_config.dart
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
      application/                power_menu_provider.dart, power_port.dart,
                                  command_power.dart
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
      models/                     dossiers et sections (catalog_nodes.dart), filtre de la bibliothèque
      application/                organisation en dossiers, agrégation sectionsProvider
  domain/                         modèles communs à la configuration, au cycle de vie et
                                  aux fonctionnalités : contrat CatalogApplication,
                                  ApplicationLaunchSpec, HomeOrder, choix matériels
  shared/
    assets/                       résolution des chemins d'images
    system/                       CommandRunner, dossier d'état
                                  (state_root.dart), StoreException
    layout/                       ResponsiveMetrics
    modal/                        modalProvider : l'emplacement unique des modales
    vdf/                          format KeyValues de Steam (lecture, édition)
    scope/                        LauncherScope : thème, traductions, dossier d'assets, taille de l'interface
    notifications/                toast_provider.dart (Toast + sévérité),
                                  level_osd.dart, native_osd_port.dart
    widgets/                      AppArtwork (résout le chemin), MinuteTicker,
                                  FreezeScope (arrêt derrière un jeu)
  providers/                      injection : services et sélection des backends
                                  (input, power, audio, game library,
                                  network, controller battery),
                                  level_osd_provider.dart (OSD volume / luminosité)

packages/launcher_ui/lib/src/     présentation, sans Riverpod ni import de l'application
  theme/                          LauncherTheme, LauncherStyle et ses rôles, LauncherMotion,
                                  LauncherUiScope (voir « Thème »)
  touch/                          Touchable, TouchInput, TouchTarget
  widgets/                        FocusFrame (cadre de focus pulsé), aides boutons, ModalPanel,
                                  lignes et cartes Console* (console_controls.dart),
                                  navigation des Paramètres, pastilles de tuile, jaquettes,
                                  LaunchScreen (écran de lancement)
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
s'ouvrir. Ouvrir le Guide referme la modale ; celles qu'il ouvre lui-même
(menu rapide sur le profil du jeu, `SwitchGameState`, `SessionSwitchState`,
`CloseGameState`) se posent **au-dessus** et lui rendent la même ligne en se
fermant. `GuideOverlayContent` les compose, pour la fenêtre Guide comme pour le
repli dans la vue principale. Le menu Options
n'agit jamais sur le cycle de vie par lui-même : le retrait d'une tuile passe
par `SettingsActions` (persistance `hidden_entries`), la fermeture par
`AppController.closeActive()`. Les effets système
restent derrière un port injecté — `PowerPort`, sélectionné par
`powerPortProvider` — pour que les tests n'éteignent jamais la machine et
qu'une nouvelle plateforme n'ajoute qu'un fichier `<os>_power.dart` plus une
branche (voir `AGENTS.md` §Portabilité).

Le retour au lancement n'est pas une modale non plus : `LaunchNotice`
(`features/home/presentation/widgets/`) regarde `lifecycleSnapshotProvider` et
monte `LaunchScreen` (`launcher_ui`) plein écran tant que
`LifecycleSnapshot.launching` est vrai : de l'appui sur **A** jusqu'au retour du
joueur au launcher (l'écran reste derrière un jeu qui dessine). L'adaptateur
retrouve la jaquette par l'id dans `catalogApplicationsProvider` ; il ne porte
pas d'état. `LaunchScreen` décode la jaquette une fois à la taille affichée,
en tire un fond flouté calculé **une seule fois** (image de 128 px de large,
agrandie ensuite, sans `BackdropFilter`), et seul l'indicateur
(`LaunchProgressBar`) bouge, dans sa propre `RepaintBoundary`. Sans jaquette,
le fond reprend les couleurs de la jaquette générée. Avec les animations
coupées, tout est instantané et l'indicateur est fixe.

Les lignes *Sources* de *Paramètres › Bibliothèque* sont des bascules
ordinaires du schéma (`settings_schema.dart`), sans vue dédiée.

### Sous-pages des Paramètres

`SettingsNavState` tient la catégorie ouverte et un curseur scellé
(`SettingsCursor`) : `SidebarCursor`, ou `ContentCursor` avec sa ligne, sa
sous-page et son activité. Une sous-page ou une édition sans curseur dans le
contenu ne s'écrit donc pas. L'activité (`SettingsActivity`) est `Browsing`,
`LearningButton` ou `EditingValue(position)` ; hors `Browsing`, le curseur est
bloqué. Si la ligne du curseur disparaît ou se désactive (matériel parti,
configuration relue), le notifier passe à la ligne voisine et abandonne
l'activité, ou revient à la barre latérale quand la catégorie entière
disparaît. Une page en lecture seule reste ouverte.

La sous-page (`SettingsSubPage`, scellé) dit quelle page remplace la liste de la
catégorie dans le panneau de contenu ; la barre latérale reste.

- `ApplicationSubPage(id)` : la configuration d'une application ajoutée
  (`ApplicationPage`). Ses lignes viennent de `kApplicationRows`
  (`application_schema.dart`) et se dessinent avec les composants `Console*`
  (`console_controls.dart`) ; les valeurs à
  plusieurs choix passent par `RowEditor<MenuEntry>`.
- `AddApplicationSubPage` : ce qui est installé (`AddApplicationList`), puis
  « Choisir un fichier… ». `installedApplicationsProvider` réunit les sources
  Flatpak et `.desktop` (`AppSourcePort`, même désactivées) et
  `GameLibraryPort.suggestions`, relues à chaque ouverture de la page.
- `GameFoldersSubPage` : les dossiers de jeux.
- `ConnectionsSubPage` : une liste de *Connexions* (Wi-Fi, Bluetooth ou
  WireGuard).

`returnRow` retient la ligne d'où la sous-page a été ouverte ; la position de
défilement de la liste est rendue par son `PageStorageKey`. La catégorie
*Applications* (`CatDef.listsApplications`) n'a pas de ligne au schéma : sa
liste est construite depuis la configuration, à la demande
(`library_pages.dart`, hauteur de ligne fixe). `SettingsNavNotifier` écoute la
configuration : si l'application ouverte disparaît (fichier rechargé), il ferme
le clavier, le navigateur et la confirmation, puis revient à la liste. Les
écritures visent toujours l'application par son id
(`SettingsActions.changeApplication`). **B** et quitter les Paramètres ferment la
sous-page ; **L / R** y butent (`nextCategory` renvoie `false`). La confirmation
de suppression est une modale du slot commun (`RemoveConfirmState`,
`RemoveConfirmDialog`), partagée avec la page *Manettes*. Les arguments se
saisissent en une ligne (`arguments_text.dart`, sans shell).

Seul le navigateur de fichiers reste un panneau par-dessus la page. Son état
(`FilePanel`, `features/games/models/`) vit dans `filePanelProvider` ;
`SettingsInput` lui donne toutes les touches tant qu'il est ouvert
(`FileBrowserInput`), et c'est l'appelant qui persiste la ligne choisie. Lister
les disques et les sous-dossiers, reconnaître un jeu (binaire ELF, `.exe`,
`.app` selon la plateforme) et savoir comment le lancer reste derrière
`GameLibraryPort`, sélectionné par `gameLibraryPortProvider`.

La catégorie *À propos* est en lecture seule : ses lignes n'ont ni action ni
pas-à-pas, mais elle est `browsable` dans le schéma (`CatDef.browsable`) :
chaque ligne prend quand même le focus, pour que la manette fasse défiler une
page plus haute que l'écran ; **A** n'y joue que le son de butée. Ce qu'elle
affiche vient de `SystemInfoPort` (sélection dans `system_providers.dart`,
`systemInfoProvider` : une lecture par session) sauf la taille de l'écran, que
chaque ligne ajoute au `SettingsView` (`withScreenSize`, pixels physiques via
`MediaQuery`) : seule la fenêtre sait sur quel écran elle est dessinée.

`SettingsPage` et `SettingsContainer` ne s'abonnent à rien : chaque entrée de la
barre latérale suit son état, le contenu suit `SettingsStructure` (quelles lignes
et applications existent), chaque ligne suit la valeur qu'elle montre, et la
barre d'aide suit `settingsHintsProvider`, une liste comparée par valeur
(`test/settings_rebuild_test.dart`). Un aperçu figé passe par
`SettingsPage(preview: …)`.

Le même navigateur sert à choisir l'image de profil et l'image d'une
application (modes `FolderPicker.avatar` et image : les images du dossier avant
ses sous-dossiers, sans ligne « Utiliser ce dossier »), le fichier d'une
application et son dossier de travail.

Les rappels **B** / **A** d'une modale sont dans son panneau
(`ModalHintFooter`, `launcher_ui`, `controller_hints.dart`), séparés de la
liste par un filet : posés dessous, ils croisaient les pastilles du dock dans
la composition de repli.

Le toast est le seul état global d'affichage qui survit à un changement de
page : `ToastLayer` (`app/toast_layer.dart`) est monté dans la
pile de `_ShellHost` (`main.dart`), pas dans une route, et regarde
`toastProvider` (`Toast` = message + `ToastSeverity`). Un message en remplace un
autre (un seul à la fois) et se retire tout seul ; la sévérité ne change que la
couleur du liseré et le glyphe, jamais le texte.

L'indicateur de volume / luminosité suit le même modèle : `LevelOsdLayer`
(`app/level_osd_layer.dart`), monté en haut à gauche de la
même pile, regarde `levelOsdProvider` (`LevelOsd` = `LevelKind` + niveau). Le
notifier est alimenté par `QuickSettingsNotifier.adjust` (touches de volume,
lignes du menu rapide) et se vide 1,5 s après le dernier changement ; rien
n'est affiché pendant que le menu rapide, qui montre déjà la valeur, est
ouvert.

## Rendu des tuiles et dossiers

L'accueil a deux vues qui partagent la même tuile (`widgets/catalog_tile.dart`,
`CatalogTile` : `AppArtwork` / `AppPlaceholderCover` / `FolderTilePreview` +
pastilles de `tile_overlays.dart` (`launcher_ui`) ; titre sélectionné via
`TileTitleBand`, bandeau fixe hors du scroll, centré sur sa tuile, jamais plus
large qu'elle (2 lignes au plus, puis « … »), ancré `ResponsiveMetrics.titleGap`
au-dessus de la tuile et borné à la zone sûre) : `tile_row.dart` pour la rangée console (les tuiles et leurs cadres sont mis en cache par `tile_cache.dart` : un déplacement du curseur ne reconstruit que le cadre quitté et le cadre atteint), et
`tile_grid.dart` pour un dossier ouvert — une grille sans dock (`HomeScreen`
le retire, `FocusNotifier.down` s'arrête à la dernière rangée) de
`Settings.home.gridColumns` colonnes au moins (`grid_columns`, 5 par défaut) qui
remplissent toujours la largeur entre les marges (`gridTileWidth`,
`gridColumnGap`) ; la hauteur suit
(`gridTileHeight`), donc les tuiles gardent le format d'image réglé. Quand les
tuiles rétrécissent pour tenir en hauteur, la largeur libérée prend des colonnes
en plus (`ResponsiveMetrics.gridColumns`). Autant de rangées visibles que la hauteur en tient
(`gridVisibleRows`, au moins une), défilement par rangées entières ; une
rangée de plus est ajoutée quand les tuiles gardent au moins 80 % de leur taille
(60 % pour passer d'une rangée à deux). Rangée et grille
partent de `ResponsiveMetrics.rowStart` (= `safeInset`), le retrait du contenu
des barres haute et basse : première carte et bord droit de la grille sont à
l'aplomb de leurs bords. La barre haute n'affiche pas le nom du dossier ouvert
(doublon du fil d'Ariane). Le basculement se fait dans
`HomeContainer._FocusedTiles` d'après `FocusState.isFolderOpen` ; la grille
publie sa longueur de rangée (`ResponsiveMetrics.gridColumns`) au notifier via
`FocusNotifier.setTilesPerRow` après la frame, pour que `↑`/`↓` déplacent d'une
rangée sans que l'état de navigation connaisse l'écran. Le fil d'Ariane du pied
de page vient de `FocusState.breadcrumb` (nom de section + titres des dossiers
ouverts).

`sectionsProvider` ouvre la liste par la rangée *Tout* (toutes les
applications, vue par défaut puisque `sectionIndex` part de 0), puis les
favoris, puis les autres rangées ; *Tout* n'existe qu'avec au moins deux
rangées et jamais en mode dossiers (`folder_sources`). L'ordre des tuiles est
décidé en amont, dans `sectionsProvider` : tri par
dernier lancement (sauf `Settings.home.order == HomeOrder.config`, où les
rangées, dossiers et favoris reçoivent un historique vide) et coupure à
`Settings.home.rowLimit` avec la tuile *Tous les logiciels*
(`catalog/application/catalog_order.dart`). Cette tuile est un dossier comme
les autres (`AllSoftwareFolder`, `catalog/models/catalog_folder_node.dart`) : ouverture, grille, retour et fil d'Ariane
n'ont rien de particulier ; son aperçu 2×2 (`FolderTilePreview`) montre d'abord
des jaquettes absentes de la rangée (`AllSoftwareFolder.shown`), puis le nombre
dans le dernier quart. Ses enfants suivent `byRecency`. Dans cette grille,
`HomeInput` détourne L/R vers `FocusNotifier.cycleLibraryFilter` : le filtre
(`LibraryFilter`, `catalog/models/library_filter.dart`, seul endroit qui dit
qui appartient à quoi) est un état éphémère de `FocusState`, remis à *Tout* à
chaque ouverture ou fermeture de dossier, et `currentEntries` l'applique ; le
pied de page affiche « ‹ nom · nombre › ». L'historique (`launch_history.dart`) est alimenté par
`SessionFollower` depuis le flux du contrôleur de cycle de vie, pas par un
`ref.listen` : un provider que plus aucun widget n'écoute est mis en pause
par Riverpod, et un lancement passerait inaperçu. Chaque entrée garde l'id, le
titre affiché et l'instant du démarrage (`LaunchRecord`), ce qui donne deux
vues : `launchOrderProvider` (les ids, pour l'ordre des rangées) et
`lastLaunchProvider` (la dernière entrée, reprise par `LastLaunchLine` dans la
bande vide sous la rangée). Le temps de jeu (`play_time.dart`,
`playTimeProvider`) est alimenté par le même `SessionFollower` : il ne compte
que l'état `running` avec l'application à l'écran, mesuré sur
`monotonicClockProvider` (arrêté pendant la veille), avec un point toutes les
5 min ; son fichier est séparé de l'historique, plafonné à 200 entrées.
`energyLogProvider` (`features/energy/`) suit la même règle, partagée dans
`OnScreenApplication` (`lifecycle/on_screen_application.dart`) ; son minuteur et
son abonnement à la batterie n'existent que jeu à l'écran.
`LastLaunchLine` n'observe que le libellé de la durée (`select`). La bande n'existe que si `HomeScreen` lui laisse
trois lignes de texte : `bandBuilder` est un emplacement, pas un drawer.

## Thème

Règle : **aucun style à la main dans un widget**. Tailles de police, couleurs,
opacités, décorations, rayons, ombres, espacements et multiplications par
l'unité responsive vivent dans `packages/launcher_ui/lib/src/theme/` ; un widget lit un rôle
nommé et ne change au plus que la couleur d'un rôle de texte
(`style.text.listItem.copyWith(color: style.colors.accent)`). Le garde-fou
`test/theme_debt_test.dart` fait échouer la suite sur `fontSize:`, `TextStyle(`,
`Colors.*` / `Color(0x…)`, `.withValues(` / `withOpacity`, `BoxDecoration(`,
`BoxShadow(`, `BorderRadius.circular(` et `* unit` / `* scale` hors du dossier
thème, dans `lib/` comme dans `packages/launcher_ui/lib/`. Il refuse aussi les longueurs chiffrées (`EdgeInsets`, `SizedBox`, `Radius`) et
les calculs sur un rôle du thème (`gap * 1.5`) dans un widget. Ses exceptions
sont listées avec leur raison (`_exceptions`) : la
géométrie de mise en page de `ResponsiveMetrics`, l'écran de secours de
`main.dart` (affiché avant tout thème), et les palettes qui sont des données
choisies par l'utilisateur (accents, images de profil, accent par défaut).

Deux niveaux, comme `UiTokens` / `AppTheme` du dépôt *kontrole* :

- **`LauncherTheme`** (`launcher_theme.dart`) : l'identité non mise à l'échelle,
  recréée quand l'accent change. Elle fabrique le `ThemeData` Material
  (`ColorScheme.fromSeed`, `TextTheme` de référence 1080p) et y enregistre
  `LauncherColors` en `ThemeExtension` (`Theme.of(context).extension`). Elle est
  portée par `LauncherUiScope` (avec la taille d'interface), que `LauncherScope`
  monte dans l'application (`context.launcher.theme`).
- **`LauncherStyle`** (`launcher_style.dart`) : ce thème résolu à **une** unité
  (1 = référence 1080p). C'est là, et seulement là, que l'unité multiplie : les
  valeurs livrées aux widgets sont finies. Un `LauncherStyleScope` à la racine
  de chaque écran le fournit ; un widget lit `context.style`.

| Fichier | Contenu |
|---|---|
| `launcher_colors.dart` | `LauncherColors` (`ThemeExtension`) : palette par rôle — `background`, `surface`, `tile`, `onSurface`, `muted`, `divider`, `accent` / `accentGlow`, `danger`, `success`, `scrim*`, `dock*`… |
| `launcher_text.dart` | `LauncherText` : styles de texte nommés par rôle et déjà à l'échelle — `screenTitle`, `categoryTitle`, `dialogTitle`, `menuItem`, `listItem`, `value`, `sectionLabel`, `body`, `bodyMuted`, `toast`, `hintGlyph`… La taille vient du `TextTheme`, jamais d'un littéral. |
| `launcher_surfaces.dart` | `LauncherSurfaces` : décorations partagées — `panel` (carte modale avec ombre), `menuRow` / `listRow` (ligne focalisée), `rowRule`, `headerBar` / `footerBar`, `toast`. |
| `launcher_radii.dart` | `LauncherRadii` : rayons partagés (`small`, `row`, `panel`, `toast`, `pill`). |
| `launcher_focus.dart` | `LauncherFocusStyle` : géométrie, couleurs et mouvement du cadre de focus. |
| `launcher_motion.dart` | `LauncherMotion` (`context.motion`) : durées `fast`, `press`, `exit`, `medium`, `bump`, `slow`, `page`, courbes `standard`, `emphasised`, `leaving`, et `ScrollController.scrollTo`. |
| `launcher_space.dart` | `LauncherSpace` : échelle d'espacements partagée (`xs`, `sm`, `md`), à l'unité de l'écran. |
| `lucide_icons.dart` | `LucideIcons` : glyphes Lucide, police fournie par l'application. |
| `filled_icons.dart` | `FilledIcons` : icônes pleines (favori), tirées de la police Material. |
| `battery_glyph_shape.dart` | `BatteryGlyphShape` : proportions de la batterie dessinée d'une manette. |
| `connections_style.dart` | Métriques et surfaces de *Connexions* et *Système* : cartes de réseaux et d'appareils, tableaux de relevés. |
| `game_config_style.dart` | Métriques et surfaces de la configuration de jeu, en plein écran ou dans les Paramètres. |
| `keyboard_style.dart` | Métriques du clavier virtuel, à son unité (celle des modales, réduite si le panneau ne tient pas). |
| `settings_style.dart`, `controllers_style.dart`, `modal_style.dart`, `home_style.dart`, `launch_style.dart` | Métriques et décorations propres à un écran (hauteur de ligne, marges, pastille, jaquette…), en getters déjà multipliés ; aussi la formule de l'unité de l'écran (`SettingsStyle.unitFor`, `ModalStyle.unitFor`). |

Les trois façons de monter l'unité : `LauncherStyleScope(unit: metrics.scale)`
pour l'accueil, `LauncherStyleScope.modal` (hauteur de l'écran × `uiScale`)
pour le Guide, les menus, les dialogues, le toast et l'écran de lancement,
`LauncherStyleScope.settings` (hauteur disponible × `uiScale`) pour Paramètres
et Manettes. Les widgets de modale se montent eux-mêmes dans leur scope, ce qui
laisse les tests et les captures les poser sous un simple `LauncherScope`
(`LauncherUiScope` dans les tests du package).

**Mouvement.** `MediaQuery.disableAnimations` est le seul interrupteur
« animations coupées » : `context.motion` rend alors des durées nulles.
`MotionGate` (`app/motion_gate.dart`) le pose à la racine de chaque vue
(fenêtre principale et fenêtre Guide) quand le réglage `animations` vaut
`false` ; l'option d'accessibilité du système l'emporte toujours. Toute
animation passe par ce rôle (`test/motion_debt_test.dart` refuse une durée
écrite en dur) ; les seules boucles (pouls du focus, barre de lancement) sont
figées par le même interrupteur. La barre de lancement s'arrête aussi d'elle-même
quand l'application a l'écran : huit derniers passages (12 s, le temps qu'une
fenêtre trouvée se mette à dessiner), puis plus aucune image.

| Mouvement | Rôle (durée, courbe) | Où |
|---|---|---|
| Soulèvement de l'élément visé (tuiles ×1,04, dock ×1,08) | `fast` 120 ms, `emphasised` / `standard` au retour | `FocusFrame(lift:)` |
| Cadre qui se resserre à l'arrivée du focus | `LauncherFocusStyle.pop`, 160 ms | `FocusFrame` |
| Enfoncement de l'élément validé (A ou toucher) | `press` 150 ms | `FocusFrame` |
| Rebond contre un bord | `bump` 220 ms | `FocusFrame` |
| Fond d'une ligne, libellés, titre sous la tuile, voyants des manettes | `fast` 120 ms | lignes, dock, `TileTitleBand`, `ControllerHint` |
| Interrupteur, niveaux, valeur d'un stepper, défilements, toast, repli du menu rapide, dossier / section / filtre de l'accueil, catégorie et sous-page des Paramètres | `medium` 180 ms | `ConsoleToggleRow`, `ConsoleSliderCard`, `ContentSwitcher`… |
| Sortie d'une modale ou d'un toast | `exit` 140 ms, fondu | `ModalPresence` |
| Entrée d'une modale (fondu et zoom 0,96) ou d'un panneau latéral (glissement), clavier virtuel, écran de lancement | `slow` 220 ms, `standard` | `ModalPanel` |
| Changement de page (fondu, léger glissement ou zoom) | `page` 260 ms, `standard` | `app/router.dart` |

Tout est transformation ou opacité, sans animation de mise en page sur les
listes (seul le menu rapide replie son bloc du haut avec `AnimatedSize`), et
aucune animation ne retarde une touche : le shell route depuis son état, pas
depuis ce qui est peint.

**Pression et butée.** `FocusFeedback` (`launcher_ui`) est un signal sans
Riverpod, fourni par `focusFeedbackProvider` et porté par `LauncherUiScope`.
Les `FocusFrame` actifs s'y inscrivent dans l'ordre où ils prennent le focus ;
seul le dernier répond. `ShellController.navigate` envoie `press()` avant de
traiter **A**, et `ShellInput.sfx` envoie `bump()` avec le son de butée.
`ModalPresence` rend muette une modale qui s'en va.

**Changement de contenu.** `ContentSwitcher(value:, child:)` rejoue une entrée
(fondu et glissement) quand `value` change. Seul le nouveau contenu bouge :
rien n'est construit deux fois, l'enfant garde son état. Sans `direction`, le
sens vient de l'ordre de deux valeurs numériques.

**Frontière du package.** Un widget de `launcher_ui` reçoit des textes déjà
traduits, des chemins déjà résolus et des valeurs simples ; l'application
l'adapte (`SettingRowTile` pour une ligne du schéma, `AppArtwork` pour une
jaquette). `packages/launcher_ui/test/dependencies_test.dart` refuse un import
de Riverpod ou de l'application.

Ajouter un style : le rôle d'abord, dans le fichier thème qui lui correspond
(partagé → `launcher_text` / `launcher_surfaces` / `launcher_colors` ; propre à
un écran → son `*_style.dart`), nommé par ce que l'élément est et non par sa
valeur ; le widget ne fait que le lire. La géométrie de mise en page de
l'accueil (tailles de tuile, positions) reste dans `ResponsiveMetrics` ; ce qui
est du style (polices, pastilles, disque du dock) est dans `HomeStyle`.

## Où ajouter du code

- **Une enum ou une valeur d'état** : `models/` de sa fonctionnalité. Un fichier dédié pour chaque enum. Les modèles n'importent pas les widgets. Le schéma des réglages contient les libellés et icônes d'affichage ; il dépend donc de Flutter mais ne contient aucun widget.
- **Une intention de navigation ou une action métier** : `application/` de la fonctionnalité. Les abonnements aux services passent par les providers d'injection existants.
- **Une touche sur une surface** : la classe de cette surface dans `app/shell/input/` (`HomeInput`, `OverlayInput`, `PowerMenuInput`…), qui traduit la touche en intentions et joue le son. `ShellController.navigate` ne fait que choisir la surface — modale de l'emplacement, puis Guide, puis route courante — et une nouvelle modale ajoute une classe et un `case` dans ce `switch`.
- **Un style (texte, couleur, décoration, espacement)** : le thème, pas le widget — voir « Thème ».
- **Un écran ou un composant** : `presentation/`. Les composants de l'accueil sont dans `widgets/` ; un petit helper privé utilisé par un seul composant peut rester dans le même fichier pour éviter une dispersion inutile.
- **Une adaptation Riverpod de route** : le fichier `*_container.dart`. Les abonnements fréquents restent proches des zones qui changent, pour préserver les optimisations de rebuild. Le container monte aussi `LauncherScopeHost` (`app/launcher_scope_host.dart`) : sous lui, thème, traductions, dossier d'assets et taille de l'interface (`uiScale`) se lisent par `context.launcher` (`shared/scope/launcher_scope.dart`) au lieu de descendre de constructeur en constructeur. Chaque écran monte un `LauncherStyleScope` qui calcule son unité d'après la hauteur disponible, multipliée par `uiScale` (voir « Thème ») : aucune taille en pixels fixes, la police vient de `LauncherTheme.fontFamily` (`Plus Jakarta Sans` embarquée, `LauncherTheme.monoFamily` pour `JetBrains Mono`). La vue Guide (`GuideWindowContent`) monte le même hôte. Les tests d'un widget isolé l'entourent d'un `LauncherScope` et, si le widget lit `context.style`, d'un `LauncherStyleScope`.
- **Une ressource réellement partagée** : `shared/`, avec un dossier nommé d'après sa responsabilité. Ne pas y déplacer un composant utilisé par un seul écran.

Le fichier `settings_model.dart` est un point d'entrée des modèles des réglages : il exporte `settings_nav_state.dart`, `settings_view.dart`, `settings_row_action.dart` et `settings_schema.dart`. Les définitions sont dans ces fichiers dédiés. `focus_state.dart` exporte les deux enums nécessaires à ses consommateurs. Les exports sont réservés aux APIs de modèles et au point d'entrée du routeur, pas aux vues.

**Sens des dépendances.** `config/`, `domain/`, `shared/`, `lifecycle/`, `i18n/`, `gamescope/` et `sway/` sont les couches basses : elles n'importent ni `features/`, ni `app/`, ni `providers/`. Un type qu'elles partagent avec une fonctionnalité va dans `domain/` (un fichier par sujet, Dart sans widget, Riverpod ni `dart:io`) ; les ports restent dans leur fonctionnalité. `test/layer_deps_test.dart` le vérifie.

Les services Linux et les packages d'entrée conservent leur structure décrite dans [monorepo.md](monorepo.md). Cette réorganisation n'ajoute pas de dépendance des packages vers l'UI. L'agrégation `sectionsProvider` appartient à `features/catalog/` ; `config/` ne fournit que la configuration locale.

Validation depuis la racine : `dart run tool/check.dart`. Les captures existantes restent opt-in avec `--goldens`. Le compteur `BuildCounter` caractérise les invalidations dans les tests, sans promettre un coût de rendu.

## Journal

`shared/logging/` est l'unique point d'entrée : `Log.<domaine>` (`app`,
`lifecycle`, `process`, `gamescope`, `sway`, `input`, `guide`, `quickMenu`,
`perf`, `catalog`, `config`, `settings`, `audio`, `power`, `network`,
`battery`) sont des `Logger` de `package:logging`. Aucun widget ni modèle
n'écrit lui-même sur stderr ou sur un fichier.

- `log.dart` : les loggers par domaine.
- `log_format.dart` : `formatLogRecord`, une ligne `horodatage NIVEAU [domaine] message` + erreur et pile indentées.
- `log_sink.dart` : `LogSink` (effet de bord injectable), `StderrLogSink`, `RotatingFileLogSink` (écriture synchrone en ajout, rotation à `maxBytes` vers `<fichier>.1`, se désactive sans exception si le disque refuse), `defaultLogFilePath` (`$XDG_STATE_HOME/switch-launcher/launcher.log`).
- `launcher_logging.dart` : `LauncherLogging.install` (appelé au début de `main`) fixe le niveau (`SWITCH_LAUNCHER_LOG`, défaut `info` en release) et branche les sinks ; sans `install`, rien n'est écrit, donc les tests n'écrivent jamais sur disque sauf s'ils passent un dossier temporaire.

Règles : journaliser les décisions et les changements d'état (jamais par image ni à chaque sondage), argv sans l'environnement, chemin de config sans son contenu, durées mesurées avec un `Stopwatch` pour ce qui touche la réactivité (Guide, menu rapide). Un échec qui remonte à l'UI est aussi journalisé là où il naît. Les packages d'entrée (`launcher_input_*`) utilisent `Logger('input')` de `package:logging` directement : la racine des loggers est partagée avec l'application. Un isolate secondaire n'hérite pas des listeners (le worker audio rebranche stderr seul).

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

## Clavier virtuel

Tout texte se demande par
`ref.read(textEntryProvider.notifier).open(TextEntryRequest(...))`
(`features/text_entry/`), qui rend un `Future<String?>` : le texte validé, ou
`null` si le clavier est fermé autrement (**B**, Échap, Guide, changement de
page, nouvelle demande). Le titre et l'indication sont passés traduits.

- **Modèle et dessin** dans `launcher_ui` : `TextKeyboardModel` (texte,
  curseur compté en graphèmes, couche, majuscules, touche visée ; immuable, une
  intention sans effet rend la même instance), `KeyboardLayout` (grille de 13
  colonnes) et `VirtualKeyboard`. Son unité est celle des modales, réduite si
  le panneau ne tient pas en hauteur (`KeyboardStyle.unitFor`).
- **Affichage** : `TextEntryLayer`, monté par `_ShellHost` au-dessus de la page
  et sous les toasts.
- **Entrées** : tant qu'il est ouvert, `ShellController.navigate` envoie tout à
  `TextEntryInput` avant les modales (volume et power exceptés), et
  `NavigationInputRegion.capture` lui donne les événements du clavier physique
  avant leur lecture comme navigation. Une même touche reçue des deux sources
  en moins de 40 ms ne compte qu'une fois. `KeyRepeater` répète alors aussi
  **X**, **L** et **R**.
- **Fermeture** : le shell l'annule à chaque changement de page et à chaque
  signal du cycle de vie (Guide compris).

## Tactile

Le tactile ne crée aucune intention : il passe par le shell comme une touche.
`touch_input.dart` (`launcher_ui`) définit `TouchTarget` (`TouchKey` : un bouton
dessiné ou un geste ; `TouchItem` : un élément d'une `TouchArea`, son index ou,
pour une modale ou le Guide, sa valeur de modèle : `PowerAction`,
`OverlayChoice`…), le widget `Touchable` et `SwipeToNavigate` (un pas du D-pad
par largeur d'élément). `TouchInput` est monté par `_ShellHost` (`main.dart`)
et par la vue Guide (`GuideWindowContent`), branché sur
`ShellController.touch`, qui délègue à `TouchRouter` : un premier appui sélectionne (méthodes `select…` des
notifiers, nouvel état de la modale), un appui sur la sélection rejoue
`navigate(NavKey.a)`, avec les mêmes garde-fous que les touches. La rangée et
la grille calculent elles-mêmes la tuile sous le doigt : leurs tuiles bougent
sous une transformation et sortent des bornes du `Stack`, où le test de
contact ne les trouverait plus. Sans `TouchInput` au-dessus, `Touchable` rend
son enfant tel quel : les tests de widgets et les goldens ne changent pas.

## Focus et sons

Tout élément sélectionnable porte `FocusFrame` (`launcher_ui`, `focus_frame.dart`) : contour cyan dessiné hors de l'élément, pulsation lente et léger rebond à l'arrivée du focus. La pulsation dure `LauncherFocusStyle.pulsePasses` demi-respirations (≈ 5 s) puis se pose sur la couleur d'accent : un écran au repos ne demande plus aucune image (`packages/launcher_ui/test/focus_frame_test.dart`). Le cadre a sa propre `RepaintBoundary`, son animation ne redessine que le contour ; le soulèvement, la pression et le rebond sont des transformations de peinture (ni reconstruction ni mise en page de l'enfant), voir « Mouvement ». Dans la fenêtre Guide, donc au-dessus d'un jeu, `FocusPulseOff` la remplace par la couleur d'accent fixe : chaque image dessinée y est prise au jeu. La pulsation se fige aussi quand `MediaQuery.disableAnimations` est actif, ce que les tests utilisant `pumpAndSettle` activent via `FakeAccessibilityFeatures(disableAnimations: true)`.

Les sons sont déclenchés par les classes de surface (`app/shell/input/`) selon le résultat de l'intention : les méthodes de navigation renvoient `true` si le curseur a bougé (tic) et `false` en butée. `soundEffectsProvider` fournit par défaut une instance jamais démarrée, donc muette ; seul `main()` démarre le worker et surcharge le provider. Les tests restent ainsi silencieux sans configuration. Le worker écrit dans un `SoundOutputPort` (ALSA sur Linux via `LinuxSoundOutput`, repli muet ailleurs), choisi par `platformSoundOutput()` dans `providers/audio_providers.dart`.

## Lignes présentes selon la machine

`MachineCapabilities` (batterie, limite de charge, extinction d'écran,
apprentissage du Guide, LED, vibration, systèmes graphiques manquants) vient de
`machineCapabilitiesProvider`. Une ligne du schéma qui en dépend porte un
prédicat `needs`. `SettingsNavNotifier` recalcule le provider à chaque usage
(`ref.refresh`) ; la page le reçoit par `SettingsStructure`.

## Désigner une catégorie ou une ligne

Le code désigne les catégories par `SettingsCategoryId` et les lignes par
`SettingsRowId` (`settings_schema.dart`), jamais par leur libellé ; seules les
lignes visées par le code ont un identifiant. Le sous-titre d'une catégorie est
dans `CatDef`. Les tables `builders`, `before` et `trailing` de `SettingsRows`
(`settings_rows.dart`) sont indexées par `SettingsRowId`.

Une ligne dessinée à droite de la précédente porte `besidePrevious` : ←/→ vont
de l'une à l'autre (`SettingsNavNotifier.alongLine`) et ↑/↓ quittent la ligne.
La page *Manettes* fait de même entre ses deux colonnes ; elle seule sait si
elles sont côte à côte et le publie (`setSideBySide`), sinon tout se parcourt
comme une liste.

`KeptPlace` (`shared/navigation/kept_place.dart`) retient la colonne quittée en
traversant une ligne plus courte (Paramètres, grille de couleurs, grille de
tuiles, menu rapide) ou l'élément quitté dans l'autre colonne (*Manettes*) :
l'aller-retour finit au même endroit. Tout autre déplacement l'oublie.

Deux places se gardent plus longtemps : la ligne où chaque catégorie des
Paramètres a été laissée, jusqu'à la prochaine ouverture (`_lastRows` de
`SettingsNavNotifier`), et la zone d'où l'on est monté aux profils de la
configuration des jeux (`GameConfigNavNotifier.leaveScope`).

`test/navigation_audit_test.dart` parcourt tous les écrans avec le vrai
`ShellController` et les vrais widgets, en 1920×1080 (100, 130 et 150 %) et en
1280×720 (150 %) : la direction mène à ce qui est dessiné là, l'aller-retour est
exact, un seul cadre est visible et entier, aucune touche n'est muette. Un
nouvel écran s'y ajoute.

## Réglages à plusieurs valeurs

Une ligne de Paramètres porte une action (`SettingsRowAction`, exécutée par
**A** : commandes, sous-écrans, bouton Guide, limite de charge), un
`RowToggle<Settings>` (interrupteur : lecture et écriture de la valeur, **A**
appelle `SettingsActions.toggle`, le libellé de la ligne fait le toast) ou un
`RowEditor<Settings>` (`lib/src/shared/editing/row_editor.dart`). L'éditeur
voit la valeur comme une position entière entre `min` et `max` :

- `NumberEditor<S>` : un nombre, `step` et `largeStep` (L/R) ;
- `ChoiceEditor<S, T>` : une liste d'options nommées, bornée aux deux bouts,
  sans grand pas. Une valeur enregistrée hors liste occupe la position -1
  (libellé *Personnalisé* ou le sien) et l'écrire ne change rien.

`S` est libre (`Settings`, une entrée de menu…). Sur une telle ligne, **A**
passe l'activité à `EditingValue` sur la position enregistrée : tant qu'elle
dure, `SettingsInput` route ←/→ et L/R vers
`SettingsNavNotifier.adjust`, et les déplacements du notifier sont bloqués. Le
bloc des couleurs (`RowLook.swatches`) prend aussi ↑/↓ (`adjustLine`) ; son
cadre entoure le bloc, puis la couleur visée une fois entré.
**A** appelle `SettingsActions.saveEdit` (rien n'est écrit si la position n'a
pas changé ; un changement de langue confirme dans la nouvelle langue), **B**
abandonne le brouillon. La ligne affiche le brouillon entre deux chevrons,
éteints aux bornes (`ConsoleStepperRow`) ; pastille, forme et niveau suivent la
valeur en cours, et la place du libellé le plus large est réservée.

## Modèle de configuration

`lib/src/config/config_model.dart` est l'unique import du modèle (des `export`).
La table `[settings]`, à plat dans le fichier, est lue en un `Settings` fait de
groupes immuables, un fichier chacun : `user`, `home`, `statusBar`, `sources`,
`sound`, `energy`, `eco` (éco batterie), `powerProfile` (profil secteur /
batterie) et `session` (délais et compositeur) ; le reste est directement dans
`Settings`. Chaque classe (`ConfigValue`) compare les champs de sa liste
`values`. `Settings.toMap` écrit toutes les clés dans l'ordre du fichier, et
`Settings.merge` fusionne clé par clé sur cette table : deux modifications
simultanées de deux réglages d'un même groupe sont conservées. Un provider
s'abonne au réglage (`select((s) => s.statusBar.showClock)`), à un groupe
seulement s'il en lit tous les champs.

## Systèmes graphiques

`features/enhancements/` décrit chaque système (`Enhancement`, ses
`EnhancementOption`) et le met en œuvre derrière `EnhancementPort`.
l'onglet *Graphismes* de la configuration de jeu les liste,
`rowHelp()` la bulle d'aide (`features/help/`), `quickPinsProvider` les lignes
ajoutées au menu rapide. Ce qui manque à la machine
(`missingEnhancementsProvider`, relu par `refresh()` à l'ouverture d'un menu) et
ce qui empêche une option d'agir (`quickPinObstacleProvider`) se lisent sur le
disque sans bloquer l'interface ; le dernier résultat connu reste affiché
pendant la relecture de la machine. Au lancement, `EnhancedProcess` enveloppe le
`ProcessPort` : `EnhancementSession.prepare` applique les choix, puis `refresh`
transmet les changements au jeu en cours. Pour un jeu Steam, le système remplit
`ApplicationLaunchSpec.wrapper` et `environment` ; `SteamLaunchOptions`
(`lifecycle/linux/steam_launch_options.dart`) pose une fois `steam-run <appid>`
dans `localconfig.vdf`, puis écrit à chaque lancement un plan que ce script lit
et efface. Un plan encore là une fois le jeu démarré : Steam n'a pas gardé
l'option (`ProcessLaunch.storeIssue`). Recette : `guide-developpeur.md` § 6.

## Performances et lectures de la machine

Le menu rapide, la configuration de jeu et les Paramètres partagent :

- `perfSettingsProvider` (`quick_menu/application/perf_settings.dart`), le seul
  chemin d'écriture d'un réglage de performance ou d'une option d'amélioration :
  enregistrement dans le profil visé, mise en place sur la machine, retour
  arrière si elle refuse. `pacedValues` / `pairedRefreshRate` y font suivre la
  fréquence d'écran à la limite d'images ;
- `machineReadingsProvider` (`quick_menu/application/machine_readings.dart`), le
  seul lecteur des valeurs de la machine à l'ouverture d'une page : chacune dit
  ce qu'elle lit, et rien n'est déclaré indisponible avant d'avoir été lu ;
- `enhancements/models/graphics_status.dart` : moteur graphique actif (MAKO,
  OptiScaler) et avertissements de conflit.

## Compositeur

L'UI ne connaît ni Sway ni le backend de cycle de vie concret : elle lit
`appControllerProvider` (typé `LifecycleControllerPort`) et
`compositorWarningProvider` (`providers/compositor_providers.dart`).
`compositorConnectorProvider` choisit le `CompositorConnector` (gamescope si
`GAMESCOPE_WAYLAND_DISPLAY` est défini, sinon Sway) et
`compositorBootProvider` démarre `AppController`. Le `connect()` du connecteur rend un
`CompositorPort` prêt, ou lève
`CompositorException` après avoir refermé ce qu'il avait ouvert : le contrôleur
reste alors null, l'accueil navigable et le lancement désactivé
(`CompositorBootFailure`). Sous gamescope, `GamescopeCompositor` ne parle qu'au contrat `X11Session` (package `launcher_gamescope`).

```text
lifecycle/
  lifecycle_controller_port.dart contrat LifecycleControllerPort (AppController ; faux dans les tests)
  app_controller.dart           machine à états d'une application, sans rien de Linux
  lifecycle_events.dart         flux sortants : états, signaux, erreurs
  overlay_coordinator.dart      menu Guide, menu rapide et retour au jeu
  overlay_mode.dart             ce qui couvre le jeu : rien, menu rapide ou Guide
  launch_state.dart             lancement en cours : réservation, annulation, voile
  launch_pipeline.dart          lancement : processus, attente de la fenêtre, présentation
  session_cleanup.dart          fin de session subie : un scénario par cas
  pause_controller.dart         séquences de pause et de reprise
  display_waker.dart            réveil de l'écran sur activité manette, espacé
  window_tracker.dart           fenêtre ↔ processus (événements, repli toutes les secondes),
                                adoption et fermeture de la fenêtre active
  paused_session_recovery.dart  réveil d'une application gelée après un crash
  guide_input_coordinator.dart  isolation de l'entrée, opérations Guide sérialisées
  ports/                        un contrat par fichier : compositeur, processus,
                                consommation, fenêtre Guide, session en pause
  linux/                        linux_process.dart (ProcessPort, setsid),
                                process_control.dart (pause, reprise, arrêt),
                                app_cgroups.dart (cgroup d'une application),
                                cgroup_usage.dart (ses comptes CPU et mémoire),
                                systemd_scopes.dart (sa création, D-Bus),
                                proc_fs.dart (/proc),
                                exit_watcher.dart (fin des processus, pidfd),
                                steam_game_launcher.dart (client Steam et reaper),
                                steam_launch_options.dart (options de lancement Steam)
sway/                           connecteur, compositeur, client IPC, trames, socket, arbre
gamescope/                      connecteur, compositeur (politique d'affichage), groupe de
                                sessions X11, attribution des appids, détection de la session
```

`ProcessScope` dit ce que visent la pause et la fermeture : un groupe de
processus (`.group`) ou un arbre (`.tree`, jeu Steam qui partage le groupe du
client). `LinuxProcess` déplace en plus chaque application, juste après son
démarrage, dans un scope systemd à elle (`switch_launcher-game-<pid>-….scope`) ;
une application Flatpak a déjà le sien. La pause gèle ce cgroup, la fermeture y
atteint aussi les processus sortis du groupe. Sans cgroup, ou pour un processus
qui vit ailleurs, les signaux prennent le relais. La **fin** d'une application
reste celle de son groupe ou de son arbre : un démon oublié dans le cgroup ne
doit pas empêcher le retour à l'accueil. Le scope est lié (`BindsTo`) à l'unité
du launcher : la fin de la session de jeu emporte un jeu gelé.

`AppController` reçoit tous ses ports : `processPortProvider` et
`pausedSessionStoreProvider` les choisissent, à côté du connecteur. Ajouter un
compositeur : un `CompositorConnector`, un `CompositorPort` et une branche dans
`compositorConnectorProvider`.

Les commandes système courtes (`systemctl`, `nmcli`, `rfkill`, `wpctl`, `df`)
passent par `CommandRunner.checked` (`shared/system/command_runner.dart`), qui
lève `CommandException` ; chaque backend la traduit dans son contrat.

Un port qui garde une ressource ouverte (D-Bus, X11) la libère dans `dispose()`,
appelé par son provider (`ref.onDispose(port.dispose)`).

**Rien ne tourne au repos.** Sur batterie, chaque réveil du processeur compte :
un backend attend un événement du noyau, il ne vérifie pas à intervalle fixe.

| Quoi | Événement | Repli |
|---|---|---|
| Manettes, touches Legion Go | `poll()` sans délai sur les nœuds evdev | — |
| Branchements (`/dev/input`) | inotify, relu 250 ms après le dernier changement | relecture toutes les 3 s |
| Fenêtres X11 (gamescope) | connexion X lisible | — |
| Fin d'un jeu Steam, d'enfants orphelins | `pidfd` (`ProcessPort.exited`) | 250 ms |
| Réseau, batteries des manettes | netlink | 5 s, 15 s |
| Écran externe (*Smart dock mode*) | uevent `drm`, option activée, ou menu rapide / Paramètres ouverts (luminosité grisée) | 15 s |
| Wi-Fi, Bluetooth, mode avion | uevent `rfkill`, menu ouvert seulement | 3 s |
| Batterie de la machine | signal D-Bus UPower | — |
| Réseaux Wi-Fi, tunnels WireGuard | signaux D-Bus NetworkManager, Paramètres ouverts (ou menu rapide, pour WireGuard) seulement | 5 s |
| Perte du Wi-Fi | signal D-Bus `StateChanged` de NetworkManager, en permanence | — |
| Retour de la manette (InputPlumber) | signaux D-Bus `PropertiesChanged`, `NameOwnerChanged`, `InterfacesAdded` / `InterfacesRemoved` | réessais bornés après un signal |

Restent sondés, faute d'événement fiable : le signal Wi-Fi et la charge des manettes (30 s),
la fenêtre d'une application et le reaper de Steam pendant un lancement.

`StreamFollowingNotifier` coupe les flux de la barre d'état tant que rien du
launcher n'est visible (`launcherUiHiddenProvider` : une application occupe
l'écran et aucun menu rapide n'est ouvert) et relit l'état au retour. Au même
moment, `FreezeWhenHidden` (`app/`, posé une fois dans `main.dart`)
arrête ce qui bouge tout seul dans les pages, sans les démonter : `MinuteTicker`
perd sa minuterie et se remet à l'heure au retour, `AppArtwork` ne décode plus
les images animées. Pas de `TickerMode` autour des pages : Riverpod y met ses
abonnements en pause et, s'ils ont manqué un changement, recalcule au retour en
pleine construction. `test/freeze_when_hidden_test.dart` vérifie qu'aucune image
n'est demandée pendant dix minutes de jeu. Les
événements bruts d'une manette (`InputService.onInput`) ne traversent les
isolates que si la page Manettes les écoute.

**Vues cachées ou couvertes.** Flutter redessine toutes les vues à chaque
image. Quand la fenêtre Guide est affichée au-dessus d'une application que le
compositeur montre (`applicationInFrontProvider`), `LauncherBinding`
(`app/launcher_binding.dart`, mixin `CoveredMainView`) n'envoie plus l'image de
la fenêtre principale au moteur ; construction et mise en page continuent. Une
dernière image part quand elle est recouverte, une autre si sa taille change,
une autre quand elle redevient visible. Pas quand le launcher est devant :
l'accueil se voit alors derrière le voile. Symétriquement, une fois créée, la
vue Guide n'est pas envoyée tant que sa fenêtre est masquée (l'embedder jette
les images d'une vue masquée). `test/launcher_binding_test.dart` compte
les images envoyées. La fenêtre Guide native est pilotée depuis une source
unique (`OverlayCoordinator` / `AppController` / `SessionCleanup`, et
`inGameNoticeProvider` pour les avis) ; `LauncherViewsRoot` se contente de
monter la `ViewCollection`.

**Cache d'images en jeu.** `imageCacheTrimmerProvider`
(`app/image_cache_trimmer.dart`, monté dans `_ShellHost`) purge
`PaintingBinding.instance.imageCache` (`clear()` + `clearLiveImages()`) et
abaisse temporairement `maximumSizeBytes` à `hiddenImageCacheMaxBytes` (8 Mo)
quand `launcherUiHiddenProvider` passe à `true`, puis restaure la limite
d'origine au retour à l'accueil ou à la fermeture (`test/image_cache_trimmer_test.dart`).

**Alertes de batterie.** `lowBatteryAlertsProvider` (`app/low_battery_alerts.dart`)
suit UPower et, en jeu, les seuls uevents du noyau pour les manettes
(`watch(periodic: false)`, aucun minuteur ; ~0,3 Mo pour l'isolate endormi,
mesuré sur PC). `LinuxBattery` partage un seul abonnement UPower entre tous ses
auditeurs (une lecture par changement, dernière valeur rejouée).

**Avis au joueur.** `inGameNoticeProvider` (`app/in_game_notice.dart`), commun
aux alertes et au mode éco : en jeu l'OSD natif, sinon un toast et la fenêtre
Guide en mode avis (`showNotice` : ni clavier, ni pointeur, ni tactile), créée à
ce moment. Un avis à la fois ; un menu ouvert entre-temps garde la fenêtre. Sa
durée ne court qu'à partir de la réponse de l'OSD : un repli tardif ne passe
jamais après un avis plus récent.

**Profils de performance.** `PerfProfileApplier`
(`features/quick_menu/application/`) garde séparés le contexte (rien, accueil,
jeu), l'état d'avant, le profil secteur / batterie et le plafond éco ;
`planLayers` (`perf_layers.dart`, sans effet de bord) calcule ce que les couches
veulent et `PerfWriter` (`perf_writer.dart`) écrit par les ports, seulement ce
qui diffère. Les passages sont sérialisés.

**Panneaux latéraux.** `ModalPanel` prend un `ModalPlacement` (`center`,
`left` pour le Guide, `right` pour le menu rapide) et un `statusStrip`
(`SystemStatusStrip`, heure et batteries). Le corps d'un panneau latéral défile
jusqu'à la ligne sélectionnée quand l'interface est agrandie ; à 100 % tout
tient sans défiler, de 1280x720 à 2560x1600.

**Menu rapide — lignes.** `quickLines(...)` (`models/quick_menu_state.dart`)
est la seule source des lignes visibles, pour le widget comme pour les touches ;
il lit un `QuickMachine` (capacités et état courant), réuni par
`quickMachineProvider` :
capacité absente = ligne masquée, blocage passager = raison sous la ligne
(`rowBlockedReason`). Le panneau ne regarde que les lignes présentes et l'en-tête ;
les rappels de boutons (`_HintFooter`, emplacement `footer` de `ModalPanel`)
suivent seuls la sélection ;
chaque ligne regarde sa valeur, donc un cran de volume ne reconstruit que la
sienne (`test/quick_menu_rebuild_test.dart`). *Avancé* déplié replie le bloc du haut en un résumé. Les
écritures de profil se suivent dans `PerfMenuNotifier.serialize`.

**Menu rapide — autonomie.** `quick_menu/application/quick_energy.dart` tire du
journal de consommation l'estimation sous le TDP (`quickForecastProvider`) et
les conseils (`quickAdviceProvider`, règles pures dans
`energy/models/energy_advice.dart`). *Optimiser ce jeu* est tenu par
`gameTunerProvider` (`app/game_tuner.dart`), nourri par `SessionFollower` : il
survit à la fermeture du menu, et son état (`TuningIdle`, `TuningRunning`,
`TuningDone`) est tout ce que la ligne affiche.

**Répétition des directions maintenues.** Les backends manette ne donnent que
des fronts (appui / relâchement) ; `app/shell/input/key_repeater.dart`
(`KeyRepeater`, délai 400 ms puis 90 ms) rejoue ↑ ↓ ← → via `ShellController.navigate`
tant que la direction est tenue. Jamais A/B/L/R… Arrêt au relâchement, à
l'appui d'une autre touche, au changement de surface (mode, modale, Guide) et
dès qu'un jeu est au premier plan ou qu'une transition tourne (le shell fournit
le jeton de surface). Le clavier répète déjà via l'OS
(`NavigationInputRegion`), sans passer par là.

**Bouton power.** En session de jeu Bazzite, logind ignore la touche
(`HandlePowerKey=ignore`, prévu pour Steam) : le launcher la lit sans grab via
une règle `EvdevPassiveKeySource` (`^Power Button$`, `KEY_POWER` →
`NavKey.power`, `input_providers.dart`). `ShellController._onNav` la passe à
`app/shell/input/power_button.dart` (`PowerButton`) avant toute surface :
l'appui demande la veille (`PowerPort.execute(PowerAction.sleep)`, échec en
toast), depuis n'importe quelle surface. Pas d'appui long : le bouton de la
Legion Go est un bouton ACPI (`PNP0C0C`) qui envoie appui et relâchement
ensemble, à l'enfoncement. Après une demande de veille, la touche est ignorée 5 s mesurées
sur l'horloge monotone (`Stopwatch`), qui n'avance pas pendant la veille :
l'appui qui réveille la machine ne la rendort pas. Backend evdev (Sway) : pas
de règle, le compositeur garde la main.

**Écran au repos.** `features/idle/` porte deux rôles distincts :
`ScreenIdlePort` empêche un bureau d'assombrir l'écran, `ScreenPowerPort`
(`linux_screen_power.dart` : `gamescopectl drm_sleep_{internal,external}_screen`,
retour de veille par le signal logind `PrepareForSleep`) l'éteint en session
gamescope dédiée (`isDedicatedGamescopeSession`, choix dans
`providers/screen_idle_providers.dart`, repli `UnsupportedScreenPower`).
La veille et le Smart Dock n'éteignent rien eux-mêmes : `ScreenArbiter` garde
leurs deux causes (veille : tous les écrans ; dock : la dalle interne), en tire
ce qui doit être allumé et l'écrit, écritures sérialisées. Ancré, un réveil
laisse la dalle éteinte ; un rallumage en échec est retenté. Il écrit tous les
écrans dès sa création : un lancement précédent tué (`SIGKILL`, plantage) peut
en avoir laissé un éteint.
`ScreenBlanker` tient le délai avec une seule minuterie, réarmée depuis la
dernière activité ; la luminosité passe par `QuickSettingsPort`
(`readBrightness` / `setBrightness`), sans être écrasée si elle a changé entre
temps, et le menu rapide attend `restoring` avant de la lire. L'appui qui
réveille est avalé à trois entrées : `ShellController._onNav` / Guide (manette),
`NavigationInputRegion.intercept` (clavier) et `WakeShield` (tactile, souris).
`SIGTERM` rallume les écrans, ceux du dock compris, avant le reste
(`releaseScreens`, `termination_providers.dart`).

**Menu rapide — consommation du jeu.** `UsagePort`
(`lifecycle/ports/usage_port.dart`) rend un relevé cumulé (`ProcessUsage` :
temps processeur, mémoire ou rien) ; `CgroupUsage` le lit dans `cpu.stat`,
`memory.current` et `memory.stat`, sans parcourir `/proc` ni bloquer l'isolate
qui dessine (`providers/usage_providers.dart`). La mémoire est `memory.current` moins
`inactive_file`, comme les outils de conteneurs. `gameUsageProvider`
(`autoDispose`) relève chaque seconde tant que la ligne est à l'écran, jamais
deux fois en même temps, et tire le
pourcentage de deux relevés ; seule cette ligne (`quick_usage.dart`) se
reconstruit.

**Menu rapide — radios.** `ConnectivityPort` (`quick_menu/application/connectivity_port.dart`)
expose `read()` / `watch()` / `setWifi` / `setBluetooth` / `setAirplaneMode` et ses propres
types (`ConnectivityStatus`, `ConnectivityException`). Linux
(`linux_connectivity.dart`, argv fixes, pas de shell, runner injecté) :
`nmcli radio wifi on|off` (polkit NetworkManager, utilisateur de la session
locale), `rfkill block|unblock bluetooth` et `rfkill block|unblock all` pour
le mode avion (`/dev/rfkill` ouvert à la session par uaccess) — rien de root,
pas de D-Bus. Lecture : `/sys/class/rfkill/*`, sans lancer de commande, relue à
chaque uevent du noyau tant que le menu est affiché
(`connectivityFollowerProvider`) ; le mode
avion est dérivé (toutes les radios connues coupées). `UnsupportedConnectivity`
masque les tuiles. Sélection dans
`providers/connectivity_providers.dart` ; état optimiste puis relu dans
`ConnectivityNotifier`. Les trois tuiles (`QuickRow.wifi/bluetooth/airplane`)
partagent une ligne du menu rapide.

**Connexions.** `WifiPort` et `WireGuardPort` (`features/network/application/`)
donnent un état scellé (`WifiState`, `WireGuardState`) par `watch()` et des
intentions : `connect`, `disconnect`, `forget`, `scan`, `importConfig`.
`LinuxWifi` et `LinuxWireGuard` passent par `NetworkManagerSource`, la frontière
D-Bus que les tests remplacent ; seul l'import d'un `.conf` lance `nmcli`, qui est
le seul à savoir le lire. Un profil créé par une première connexion qui échoue
est supprimé. Une erreur arrive en `NetworkException`, dont le message est une
clé de traduction. Le décodage D-Bus est partagé avec BlueZ
(`shared/system/dbus_values.dart`). *Paramètres › Connexions* montre trois listes
de `ConnectionEntry` (`connectionEntriesProvider`) ; `connectionCursorProvider`
garde le curseur sur son réseau quand la liste bouge. A et Y passent par
`ConnectionActions`, et par `BluetoothActions` pour le Bluetooth, commun avec la
page *Manettes*. Dans le menu rapide, `WireGuardNotifier.step` montre tout de
suite le choix, puis n'écrit qu'une bascule à la fois (`LatestWins`) en relisant
l'état réel : jamais deux tunnels montés ensemble.

**Bande Wi-Fi.** `WifiPort.setBand` écrit `802-11-wireless.band` du profil
NetworkManager (`Update` sans les secrets, que NetworkManager garde), puis
rejoint le réseau s'il est en service ; un échec rétablit la bande précédente.
`WifiNetwork.bandChoices` propose les bandes de la carte
(`WirelessCapabilities`), et non celles où le réseau est vu : une fois connectée,
la console ne voit souvent plus que la sienne. Le choix est
`WifiBandState`, dans l'emplacement modal.

**Rester sur une borne.** `WifiPort.setStays` écrit l'adresse de la borne en
service dans `802-11-wireless.bssid`, puis rejoint le réseau ; un échec rétablit
le réglage précédent. NetworkManager ne demande alors plus de recherche
périodique à `wpa_supplicant` (`bgscan`), qui ne change plus de borne. Changer
de bande libère l'ancienne borne, puis garde celle qui a été rejointe. L'aide
(`WifiPage.help`) s'ouvre avec **+**, qui sur cette page ne change donc pas de
catégorie.

**Page d'un réseau Wi-Fi.** `WifiNetworkSubPage` est la seule sous-page ouverte
depuis une autre : elle garde sa liste (`ConnectionsSubPage`), où B revient.
`wifiPageProvider(ssid)` réunit le réseau et ses mesures
(`WifiPort.watchDetails`, un flux à part : une variation du signal ne
reconstruit pas la liste). `WifiPage.items` donne les lignes, une mesure
inconnue n'en a pas ; `wifiPageCursorProvider` garde le curseur sur la sienne et
ferme la page d'un réseau oublié ou hors de portée.

**Relance du Wi-Fi.** `WifiRecoveryPort` dit quand le lien est perdu sans qu'on
l'ait demandé (`activated` → `failed` chez NetworkManager) et sait relancer la
carte. `WifiRecovery`, monté par `_ShellHost` et actif aussi pendant un jeu,
laisse 10 s au système puis relance, une fois par coupure. `LinuxWifiRecovery`
n'a que le droit de démarrer `switch-launcher-wifi-reset.service` (root,
facultatif), qui détache puis rattache le pilote de la carte.

**Import WireGuard depuis un téléphone.** `PhoneImportPort.open` rend le lien
d'une page tant qu'on l'écoute, et confie ce que le téléphone envoie à
l'application, qui accepte ou refuse avec un message déjà traduit.
`HttpPhoneImport` n'écoute que sur l'adresse IPv4 du réseau local (celle de
`NetworkPort`), sur un port libre ; `PhoneImportPage` décide de chaque réponse,
sans serveur : chemin aléatoire (50 bits), 64 Kio au plus, plus rien après un
envoi accepté. `phoneImportLinkProvider` ouvre la page quand `PhoneImportDialog`
apparaît et la ferme avec lui, ou au bout de 2 minutes.
`WireGuardConfig.parse` vérifie le texte et en tire ce que montre
`TunnelConfirmDialog` ; rien n'est ajouté sans confirmation.
`LinuxWireGuard.addTunnel` écrit le fichier dans un dossier `0700` de
`XDG_RUNTIME_DIR`, le temps de la commande `nmcli`. Le QR code est dessiné par
`QrCodeView` (`launcher_ui`, encodeur `QrCode` : octets, correction M, versions
1 à 6). Une fenêtre plus haute qu'un petit écran baisse son unité
(`ModalScope.designHeight`).

**Menu rapide — capteurs de la manette.** `PadSensorsPort`
(`quick_menu/application/pad_sensors_port.dart`) : `read()`, `set(PadSensor, on:)`,
`resets`. Implémentation `InputPlumberPadSensors`, sur la propriété D-Bus
`FilteredEvents` (sans root) lue et écrite par `InputPlumberFilterSource`
(package `launcher_input_inputplumber`) : chaque écriture remplace tout le
filtre, ne nomme que des capacités annoncées, puis est relue, car un refus
d'InputPlumber n'apparaît que dans son journal. `PadSensorsKeeper`, créé par le
shell, remet le choix enregistré (`pad_sensors.json`, à côté de
`perf_profiles.json`) au démarrage et 1,5 s après chaque `resets`. Les deux
tuiles (`QuickRow.touchpad/gyroscope`) ont leur propre ligne ; sans
InputPlumber, `UnsupportedPadSensors` les masque. Le filtre agit après la
lecture du capteur : il ne réduit pas le travail d'InputPlumber au repos.
Sélection dans `providers/pad_sensors_providers.dart`.

## Design system — slate froid & séparation Focus ≠ État actif

Toutes les surfaces, états actifs et cadres de focus consomment les tokens
uniques de `packages/launcher_ui/lib/src/theme/` :

- **Surfaces** (`LauncherColors`) :
  - `background` (`#1B212C`) : fond principal des pages.
  - `surface` (`#252D3B`) : tiroirs (`QuickMenu`, `OverlayMenu`), modales.
  - `chrome` (`#1F2632`) : barre haute, rail vertical `L`/`R` du menu rapide,
    sidebar (`SettingsPage`, `GameConfigPage`) et pied de page des glyphes.
  - `dockButton` (`#435168`) : boutons ronds de l'accueil, nettement plus clairs
    que le fond.
  - `tile` (blanc 7 %), `focusedFill` (blanc 12 %), `divider` (blanc 12 %).
  - `onSurface` (`#F4F7FB`), `muted` (`#A5B4C7`).
  - `packages/launcher_ui/test/colors_contrast_test.dart` garde les textes à
    4,5:1 au moins sur chaque surface. Le fond de l'indicateur natif
    (`native/daemon/src/osd_wayland.cc`) reprend `surface`.
- **Jaquettes** : montrées telles quelles, sans dégradé ni voile. Seul le fond
  flouté de l'écran de lancement reçoit un voile uni (`launchVeil`).
- **Focus manette ≠ État actif** (`LauncherFocusStyle` & `LauncherColors`) :
  - **Focus** : contour fixe **blanc net 2 px** (`focusOutline`, `#F4F7FB`)
    avec halo discret `accentHalo` (28 % de `accent`). Aucune pulsation
    continue.
  - **État actif** : `accent` plein avec `onAccent` contrasté selon la
    luminance (`ConsoleSegmentedControl`, interrupteurs), ou `accentSoft` (18 %) +
    bordure 1 px `accentBorder` (42 %) + icône `accent` (tuiles radio,
    `WireGuard` actif, bouton d'onglet actif du rail `QuickMenu`, élément
    actif de sidebar).
- **Accent par défaut** : Cyan Bazzite (`#38BDF8`), White (`#F4F7FB`).
- **Points d'entrée mutualisés** :
  - `ApplicationCover` (`lib/src/shared/widgets/application_cover.dart`) :
    jaquette carrée unique (URI `artwork` ou chemin `picture`) avec repli
    propre vers `AppPlaceholderCover`, partagée par `Applications`,
    `ApplicationPage`, `OptionsMenu`, `OverlayMenu` et `SwitchGameDialog`.
  - `ModalPanel.sideRail` (`packages/launcher_ui/lib/src/widgets/modal_panel.dart`) :
    rail vertical `L`/onglets/`R` du menu rapide.
