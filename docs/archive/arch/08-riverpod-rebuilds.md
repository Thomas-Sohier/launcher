# Architecture — 08. Riverpod 3 & minimisation des rebuilds

> Historique. Depuis, `homeLayoutSettingsProvider` et `statusBarSettingsProvider`
> sont devenus `homeLayoutProvider` (`HomeLayout`) et `statusBarPrefsProvider`
> (`StatusBarPrefs`). Règles en vigueur : `docs/guide-developpeur.md` § 4 et 5.

Projet sur `flutter_riverpod: ^3.0.0`.
Objectif : éliminer les pollers/abonnements permanents, corriger l'oubli de
`settings.avatar` dans `homeSettingsProvider`, et descendre la granularité des
rebuilds à l'item (zéro rebuild de liste/sidebar/barre d'état lors d'un
déplacement de focus ou d'un tick matériel).

> **Validation (machine avec Flutter/Dart)** : `dart run tool/check.dart`.
> S'appuyer sur `BuildCounter` (`lib/src/shared/diagnostics/build_counter.dart`)
> pour verrouiller chaque gain par un test de rebuild.

## Ordre d'exécution & chevauchements

- **Parallélisables immédiatement (aucun conflit avec `06`/`07`)** :
  - **`R1`** (`network_providers.dart`, `battery_providers.dart`, `controller_battery_providers.dart`, `controllers_diagnostics_provider.dart`).
  - **`R2`** (`config_providers.dart` + découpage `homeSettingsProvider` → impact mineur dans `home_container.dart`).
  - **`R3`** (`catalog_provider.dart` — indépendant).
  - **`R7`** (micro-sélecteurs `pause_overlay.dart`, `launcher_views.dart`, `controllers_container.dart`, `home_container.dart`).
- **À coordonner** :
  - **`R4`** (tuiles isolées dans `tile_row.dart` / `tile_grid.dart` / `home_container.dart`) : **après** `docs/archive/arch/07-app-cards.md` (`U2`, `U5`).
  - **`R5`** (hosts granulaires dans `settings_page.dart` & `settings_providers.dart`) : **après** `docs/archive/arch/06-settings.md` (`S3`–`S6`).
  - **`R6`** (granularité diagnostic `ControllersContainer` par `eventPath` + throttle `abs`) : **après** `R1`.

---

### [x] R1 — Passer les pollers et diagnostics en `autoDispose`
- **Fichiers** :
  - `lib/src/providers/network_providers.dart` (ligne 25)
  - `lib/src/providers/battery_providers.dart` (ligne 23)
  - `lib/src/providers/controller_battery_providers.dart` (lignes 31, 42–65)
  - `lib/src/features/controllers/application/controllers_diagnostics_provider.dart` (lignes 44, 67)
- **Problèmes** :
  1. **Aucun `.autoDispose` dans tout `lib/`** : une fois lus, `networkStatusProvider`, `batteryStatusProvider` et `controllerBatteriesProvider` restent abonnés pour toujours, même si l'utilisateur masque l'icône (contredit le commentaire de `home_container.dart:101`).
  2. **`controllersInputProvider`** reste abonné à `inputService.onInput` **après la fermeture de la page *Manettes*** et alloue des copies de `Map`/`Set` à chaque mouvement de stick en jeu ou à l'accueil.
  3. **`controllerBatteriesByDeviceProvider`** (lignes 42–65) retourne une `Map` neuve à chaque recalcul (pas d'égalité par contenu → propagation inutile vers `weakestControllerBatteryProvider` et `ControllersContainer`).
- **Action** :
  - Passer ces `NotifierProvider` en `NotifierProvider.autoDispose` (Riverpod 3) afin que `ref.onDispose(subscription.cancel)` se déclenche réellement dès qu'aucun widget ne les écoute.
  - Vérifier le comportement des tests qui font `container.read(...)` sans `listen(...)` (ajouter un abonnement ou `keepAlive` explicite seulement si nécessaire dans un test, jamais en prod).
  - Envelopper le résultat de `controllerBatteriesByDeviceProvider` dans une comparaison de contenu (`mapEquals` via un petit `ValueMap`, sur le modèle de `shared/collections/value_collections.dart`).
- **Vérification** : tests vérifiant que `cancel()` est bien appelé quand `showNetwork = false`, `showBattery = false`, `showControllerBattery = false`, et en quittant la page *Manettes*.

### [x] R2 — Corriger `settings.avatar`, découper `homeSettingsProvider` et affiner `config_providers.dart`
- **Fichiers** : `lib/src/providers/config_providers.dart` (lignes 268–323), `lib/src/features/home/presentation/home_container.dart` (lignes 75–113), `lib/src/features/home/presentation/widgets/status_bar.dart`.
- **Problèmes** :
  1. **Bug** : `settings.avatar` manque dans le record `.select(...)` de `homeSettingsProvider` (lignes 306–319) — changer son avatar ne rebuild pas la barre d'état tant qu'aucun autre champ de l'accueil ne change.
  2. `homeSettingsProvider` mélange layout de l'accueil (`background`, `tileAspectRatio`, `cornerRadiusFraction`, `overscanSafeAreaFraction`, `uiScale`) et barre d'état (`showClock`, `showDate`, `clockFormat`, `showNetwork`, `showBattery`, `showControllerBattery`, `userName`, `avatar`) : basculer `showClock` rebuild **`HomeScreen`, `Dock`, tuiles et footer**.
  3. `inputBindingsProvider`, `folderSourcesProvider`, `hiddenEntryIdsProvider`, `favoriteEntriesProvider` et `gameFoldersProvider` (lignes 268–294) font tous `ref.watch(settingsProvider)` sans `.select(...)` : chaque changement de volume exécute ces 5 providers et alloue de nouveaux `ValueSet`/`ValueList`.
- **Action** :
  - Remplacer `ref.watch(settingsProvider)` dans ces 5 providers par un `.select(...)` ciblé (avec record Dart 3 pour `inputBindingsProvider`).
  - Remplacer `homeSettingsProvider` par deux records Dart 3 (égalité par valeur gratuite) :
    - `homeLayoutSettingsProvider` (`background`, `cornerRadiusFraction`, `overscanSafeAreaFraction`, `tileAspectRatio`, `uiScale`).
    - `statusBarSettingsProvider` (`userName`, **`avatar`**, `showClock`, `clockFormat`, `showDate`, `showNetwork`, `showBattery`, `showControllerBattery`).
  - Isoler les sous-éléments dynamiques de `StatusBar` (`_NetworkSlot`, `_OwnBatterySlot`, `_ControllerBatteriesSlot`) pour qu'un changement de batterie ne reconstruise ni l'horloge, ni le réseau, ni l'avatar.
- **Vérification** :
  - test : changer `avatar` rebuild bien l'avatar ;
  - test (`BuildCounter`) : basculer `showClock` donne **0 rebuild** sur `HomeScreen`/tuiles/dock.
- **Statut (sous-éléments)** : Réalisé : `StatusBar` accepte `controllerBatteriesSlot`/`networkSlot`/`batterySlot` ; `home_container.dart` fournit `_ControllerBatteriesSlot`, `_NetworkSlot`, `_OwnBatterySlot` (chacun suit son `show*` et son provider), l'horloge et la date restent dans `_MinuteTicker`. Test : `test/status_bar_rebuild_test.dart` (une variation de batterie/réseau/manettes ne reconstruit que son slot).

### [x] R3 — Affiner `sectionsProvider` et `favoritesSectionProvider` dans `catalog_provider.dart`
- **Fichier** : `lib/src/features/catalog/application/catalog_provider.dart` (lignes 26–161).
- **Problèmes** :
  1. `sectionsProvider` (lignes 109–113) appelle `ref.watch(launchOrderProvider)` **même quand `homeOrder == HomeOrder.config`** : chaque lancement d'app recalcule inutilement toutes les sections.
  2. `favoriteEntriesProvider` est observé dans `sectionsProvider` (ligne 128) : épingler un favori reconstruit toutes les autres sections (Steam, Flatpak, Jeux, Applications).
  3. `sectionsProvider` retourne `List.unmodifiable(...)` sur une branche (ligne 143) et une `List` mutable sur l'autre (ligne 151).
- **Action** :
  - Ne faire `ref.watch(launchOrderProvider)` que lorsque `homeOrder == HomeOrder.recent`.
  - Extraire `favoritesSectionProvider` pour ne pas reconstruire les sections non-favorites lors d'un toggle favori (Y).
  - Retourner systématiquement une `List.unmodifiable(...)` (et envisager `ValueList` si utile en aval).
- **Vérification** : tests vérifiant qu'un nouvel historique ne recalcule pas `sectionsProvider` en mode `HomeOrder.config`.
- **Statut** : Réalisé : `_baseSectionsProvider` (rangées hors favoris) ; `sectionsProvider` = favoris + base, `List.unmodifiable`. La grille « Tous les logiciels » n'est observée que par une rangée coupée. `LauncherConfig.withSettings` conserve la même liste `sections` (avant, chaque sauvegarde recréait la liste et recalculait le catalogue). Tests : `test/catalog_recompute_test.dart`.

### [x] R4 — Isoler le focus par tuile dans `TileRow` / `TileGrid`
- **Fichiers** : `lib/src/features/home/presentation/home_container.dart` (lignes 170–200), `lib/src/features/home/presentation/widgets/tile_row.dart`, `lib/src/features/home/presentation/widgets/tile_grid.dart`.
- **Dépend de** : `docs/archive/arch/07-app-cards.md` (`U2`, `U5`).
- **Problème** : `_FocusedTiles` observe `selectedTileIndexProvider` et passe `selectedIndex` en prop à `TileRow`/`TileGrid`, reconstruisant **toutes les tuiles visibles** à chaque déplacement gauche/droite (à l'inverse de `Dock`, déjà isolé par `_DockButton` dans `dock.dart:88–92`).
- **Action** :
  - Aligner `TileRow`/`TileGrid` sur le pattern de `Dock` : introduire un `_TileFocusSlot` (`ConsumerWidget`) par index qui observe `focusProvider.select((s) => s.region == FocusRegion.tiles && s.tileIndex == index)` et `favoriteEntryIdsProvider.select((s) => s.contains(entry.id))`.
  - `TileTitleBand` (`U2`) observe seul `(selectedIndex, focused)` pour mettre à jour le titre flottant.
- **Vérification** : test `BuildCounter` — un déplacement droite/gauche reconstruit **≤ 2 tuiles** (+ bandeau titre) et **0** rebuild du dock/status/footer.
- **Statut** : Réalisé : `TileRow`/`TileGrid` gardent `selectedIndex`/`focused` (défilement, cadre de focus) mais les `CatalogTile` sont mis en cache (`tile_cache.dart`) : un déplacement ne reconstruit aucune tuile ni le dock (`test/home_rebuild_test.dart`). Écart : pas de `_TileFocusSlot` Riverpod, les widgets restent utilisables sans `ProviderScope`.

### [x] R5 — Affiner les abonnements de `SettingsPage` et `settingsViewProvider`
- **Fichiers** : `lib/src/features/settings/presentation/settings_page.dart` (lignes 117–162), `lib/src/features/settings/presentation/settings_container.dart` (lignes 20–42), `lib/src/features/settings/application/settings_providers.dart` (lignes 160–203), `lib/src/features/settings/models/settings_view.dart`.
- **Dépend de** : `docs/archive/arch/06-settings.md` (`S3`–`S6`).
- **Problèmes** :
  1. `_SettingsSidebarHost`, `_SettingsContentHost` et `_SettingsHintHost` font tous un `ref.watch(settingsNavProvider)` complet : déplacer le curseur ou ajuster un stepper (`editValue`) reconstruit la sidebar, toute la liste et la hint bar.
  2. `settingsViewProvider` (lignes 160–203) observe en bloc réseau (même les barres Wi-Fi qui ne changent pas l'IP !), système, jeux, manettes, guide et `allEntries`, et retourne un `SettingsView` **sans `operator ==`**.
  3. `settings_container.dart:37` fait `ref.watch(settingsProvider)` en entier, reconstruisant tout `SettingsPage` à chaque sauvegarde d'un réglage non affiché.
- **Action** :
  - Sur `settingsViewProvider` : utiliser `networkStatusProvider.select(...)` pour ne retenir que l'IP (`String?`), ajouter `operator ==` / `hashCode` sur `SettingsView` (ou éclater en petits providers par donnée consommée par les lignes visibles).
  - Dans `settings_page.dart` :
    - `_SettingsSidebarHost` ne regarde que `settingsNavProvider.select((n) => (n.categoryIndex, n.onContent))`.
    - `_SettingsContentHost` ne regarde que `(n.categoryIndex, n.learning)`.
    - Chaque ligne interactive (`_SettingRowHost`) regarde uniquement sa sélection (`n.onContent && n.rowIndex == rowIndex`) et son `editValue` quand sélectionnée.
    - `_SettingsHintHost` ne regarde que le record `(n.onContent, n.editing, n.categoryIndex, n.rowIndex)` (ou les données de hint calculées).
- **Vérification** : test `BuildCounter` — un `adjust()` sur un stepper produit **0 rebuild** de la sidebar et **0 rebuild** des autres lignes.
- **Statut** : Réalisé : hôtes sidebar/contenu/hint sur `select`, `_SettingRowHost` par ligne, `SettingsView ==`, adresse IP seule depuis `networkStatusProvider`, `SettingsContainer` ne surveille plus `settingsProvider` (`test/settings_rebuild_test.dart`).

### [x] R6 — Granularité par manette sur `ControllersContainer` (+ throttle `abs`)
- **Fichiers** : `lib/src/features/controllers/presentation/controllers_container.dart` (lignes 18–31), `lib/src/features/controllers/application/controllers_diagnostics_provider.dart` (lignes 9–65).
- **Dépend de** : `R1`.
- **Problème** : `ControllersContainer` regarde `controllersInputProvider` en entier, reconstruisant toute la page (liste des manettes, batteries, header) à chaque événement bouton/axe evdev (60–250 Hz sur un stick). De plus, `ControllerInputSnapshot` n'implémente pas `operator ==` / `hashCode`.
- **Action** :
  - Ajouter un sélecteur par `eventPath` (`controllersInputForProvider(eventPath)` ou `select((m) => m[path])`) consommé uniquement par la zone de diagnostic de la manette concernée.
  - Ne publier un nouvel état d'axe que si la valeur a changé (et envisager un throttle léger ~33 ms / 30 Hz sur les événements `abs` si mesuré utile sur la Legion Go).
  - Implémenter `operator ==` / `hashCode` (ou ignorer un `abs` identique dans `apply()`).
- **Vérification** : envoyer un flux `abs` sur la manette A ne reconstruit pas la carte de la manette B ni le header de la page.
- **Statut** : Réalisé : `controllersInputForProvider(eventPath)` + `_InputHost` autour du panneau de test, `ControllerInputSnapshot ==` (hors `lastActivity`), un état identique n'est pas republié. Pas de throttle 30 Hz (non mesuré). L'activité affichée sur la carte n'est plus mise à jour en direct (seul le panneau de test l'est).

### [x] R7 — Micro-sélecteurs ciblés (gains immédiats sans risque)
- **Fichiers** :
  - `lib/src/features/home/presentation/home_container.dart` (ligne 47) : `themeProvider.select((t) => t.colors.background)`
  - `lib/src/features/settings/presentation/settings_container.dart` (ligne 24) : `themeProvider.select((t) => t.colors.background)`
  - `lib/src/features/controllers/presentation/controllers_container.dart` (ligne 34) : `themeProvider.select((t) => t.colors.background)`
  - `lib/src/app/launcher_views.dart` (lignes 46, 80, 108–109) : `launcherViewsProvider.select((v) => v.guideViewId)`, `themeProvider.select((t) => t.material)`, `lifecycleSnapshotProvider.select((s) => s.value?.title)`
  - `lib/src/features/overlay/presentation/pause_overlay.dart` (lignes 26–28) : `lifecycleSnapshotProvider.select((s) => s.value?.title)`
- **Action** : remplacer les `ref.watch(...)` complets ci-dessus par les `.select(...)` correspondants.
- **Vérification** : tests existants verts (`dart run tool/check.dart`).

---

## À ne pas toucher ici
- Ne pas migrer vers `riverpod_generator` / `@riverpod` (build_runner) sans demande explicite : les `NotifierProvider` / `Provider` Riverpod 3 manuels déjà en place sont clairs et zéro codegen.
- Ne pas réécrire `FocusNotifier` ni `ShellController` en streams globaux.
- Ne pas ajouter d'égalité complexe sur des arbres d'objets non nécessaires là où un **record Dart 3** dans `.select(...)` suffit.
