# 09 — Déduplication & mutualisation

Passe finale de factorisation transversale (widgets, états, providers, utilitaires)
pour supprimer le copier-coller restant et stabiliser la maintenance avant de
nouvelles features.

> **Périmètre non dupliqué** : les factorisations déjà spécifiées ailleurs ne
> sont pas répétées ici — voir les renvois en fin de fichier (`A4`, `A6`, `B2`,
> `B3`, `U2`, `U3`, `R1`).
>
> **Validation (sur machine avec Flutter/Dart)** :
> `dart run tool/check.dart`, puis vérifier les goldens modaux/accueil/réglages
> (`flutter test test/screenshot_test.dart`). Respecter `test/theme_debt_test.dart`
> : tout style passe par `context.style`.

## Résumé des tâches

| ID | Cible | Impact | Risque |
|---|---|---|---|
| [x] `D1` | Modales (`ModalPanel`, `ModalHeader`, `ModalMenuItem`, `ModalConfirmDialog`) | Élevé (~250 lignes supprimées) | Faible → Moyen |
| [x] `D2` | Contenu Guide partagé (`GuideOverlayContent`) | Moyen (cohérence 1 vue / 2 vues) | Faible |
| [x] `D3` | États modaux, sélection circulaire & navigation `modal_input` | Moyen (sécurité `==` + DRY) | Faible |
| [x] `D4` | Providers `Stream` (`network`, `battery`, `controller_battery`) | Faible → Moyen | Faible |
| [x] `D5` | Shell de route commun (`LauncherRouteScaffold`) | Faible | Faible |
| [x] `D6` | Résolution d'assets & images (`resolveAssetPath` / `AppArtwork`) | Moyen | Faible |
| [x] `D7` | Réduction de `_mergeSettings` (`config_providers.dart`) | Élevé (anti-oubli de champ) | Moyen |

---

## [x] `D1` — Unifier la famille des modales (`packages/launcher_ui/lib/src/widgets/modal_panel.dart`)

### Constat vérifié
Six overlays / modales dupliquent la même coquille visuelle et des lignes quasi
identiques :
- `lib/src/features/power/presentation/power_menu.dart` (`LauncherStyleScope.modal` ligne 36, `ModalHintFooter` ligne 89)
- `lib/src/features/power/presentation/power_confirm_dialog.dart` (ligne 33, `ModalHintFooter` ligne 106)
- `lib/src/features/session_switch/presentation/session_switch_dialog.dart` (ligne 36, `ModalHintFooter` ligne 102)
- `lib/src/features/overlay/presentation/overlay_menu.dart` (ligne 79, `ModalHintFooter` ligne 138)
- `lib/src/features/options/presentation/options_menu.dart` (ligne 39, `_OptionsItem` lignes 187–241)
- `lib/src/features/quick_menu/presentation/quick_menu.dart` (ligne 47, `ModalHintFooter` ligne 122)

Duplications précises :
1. `LauncherStyleScope.modal` + `Builder` + voile `style.colors.scrim` + `Container(width: modal.panelWidth, decoration: style.surfaces.panel)`.
2. En-tête : `Padding(modal.headerPadding)` + icône + `headerIconGap` + `Expanded(Text(dialogTitle))` + `Rule()`.
3. **Widget de ligne** copié-collé à l'identique dans les 5 menus à choix (`_OptionsItem`, items de `power_menu`, `power_confirm_dialog`, `session_switch_dialog`, `overlay_menu`) : `Padding(itemMargin)` → `FocusFrame` → `AnimatedContainer(itemHeight, itemPadding, menuRow)` → `Icon(danger vs onSurface)` → `itemIconGap` → `Expanded(Text(menuItem))`.
4. **Incohérence visuelle** : `options_menu.dart` (lignes 166–179) affiche encore ses rappels `B`/`A` **à l'extérieur** sous le panneau, alors que les 4 autres menus (plus `quick_menu.dart`) utilisent `ModalHintFooter` **dans** le panneau.
5. `launch_notice.dart` (ligne 25) et `toast_layer.dart` (lignes 24–25) répètent aussi l'enveloppe `LauncherStyleScope.modal` (+ `LauncherScopeHost` pour `toast_layer`).

### Actions
1. Créer `packages/launcher_ui/lib/src/widgets/modal_panel.dart` avec :
   - `ModalPanel` : enveloppe `LauncherStyleScope.modal`, voile `scrim`, centrage (ou alignement optionnel pour `QuickMenu`), `Container` `modal.panelWidth` / `style.surfaces.panel`, option `footer: ModalHintFooter(...)`.
   - `ModalHeader` : icône (ou leading libre pour la jaquette d'`OverlayMenu`), titre, `Rule()` optionnelle.
   - `ModalMenuItem` : ligne réutilisable (`icon`, `label`, `highlighted`, `destructive`). Chaque menu garde son micro-`select` sur son propre provider.
   - Optionnel : `ModalConfirmDialog` mutualisant le corps binaire *Annuler / Action destructive* entre `PowerConfirmDialog` et `SessionSwitchDialog`.
2. Migrer `PowerMenu`, `PowerConfirmDialog`, `SessionSwitchDialog`, `OverlayMenu` et `OptionsMenu` dessus.
3. Trancher l'emplacement du footer d'`OptionsMenu` : le passer sur `ModalHintFooter` dans le panneau pour uniformiser toutes les modales (et mettre à jour les goldens `options_*.png` si présents).

### Réalisé
`ModalPanel` / `ModalHeader` / `ModalMenuItem` dans `packages/launcher_ui/lib/src/widgets/modal_panel.dart` (le panneau se monte sous `LauncherStyleScope.modal`, posé par chaque modale) ; Power, confirmation, SessionSwitch, Guide et Options migrés, footer d'Options désormais dans le panneau (goldens `options_*` à regénérer après revue). `ModalConfirmDialog<T>` (corps binaire, sélection via `isSelected(ref, choice)`) utilisé par `PowerConfirmDialog` et `SessionSwitchDialog` ; `ModalScope` (scope `modal` + `Builder`) et `ModalScrim` (voile + alignement) ; `ModalPanel(side: true)` pour `QuickMenu` ; `launch_notice` (`ModalScrim` à `scrimLaunch`) et `toast_layer` (`ModalScope`) migrés.

### Vérification
- Aucun style hors `context.style` (`test/theme_debt_test.dart`).
- Les tests widget des modales passent sans régression de touch target (`TouchItem`).
- Comparaison visuelle des goldens `power_menu_*`, `power_confirm_*`, `session_switch_*`, `overlay_*`, `quick_menu_*`.

---

## [x] `D2` — Unifier `PauseOverlay` et `_NativeOverlaySurface`

### Constat vérifié
Deux widgets construisent exactement la même pile `OverlayMenu + PowerMenu + PowerConfirmDialog` à partir de `lifecycleSnapshotProvider` et `appControllerProvider?.active` :
- `lib/src/features/overlay/presentation/pause_overlay.dart` (lignes 26–38) — vue principale (fallback mono-vue).
- `lib/src/app/launcher_views.dart` (`_NativeOverlaySurface`, lignes 108–121) — vue native secondaire (`gtk-layer-shell`).

### Actions
1. Extraire un widget partagé `GuideOverlayContent` (par ex. dans `lib/src/features/overlay/presentation/pause_overlay.dart` ou un fichier dédié dans `overlay/presentation/`).
2. L'utiliser dans `PauseOverlay` (après la garde `!visible || nativeWindowVisible`) et dans `_NativeOverlaySurface` (après la garde `overlayProvider == null`).
3. Profiter de la passe pour appliquer les micro-`select` sur `lifecycleSnapshotProvider` décrits dans `R7` (`docs/archive/arch/08-riverpod-rebuilds.md`) : ne pas dépendre de tout le snapshot quand seul `title` est lu.

### Réalisé
`GuideOverlayContent` dans `pause_overlay.dart`, utilisé par `PauseOverlay` et `_NativeOverlaySurface`.

### Vérification
- Tests de la vue Guide native et du fallback mono-vue inchangés.
- Un seul endroit à modifier si une modale doit aussi apparaître par-dessus l'overlay Guide.

---

## [x] `D3` — Mutualiser états modaux, cycle circulaire et `modal_input`

### Constat vérifié
1. **Providers de projection du slot modal** quasi identiques :
   - `lib/src/features/power/application/power_menu_provider.dart` (lignes 14–27)
   - `lib/src/features/options/application/options_menu_provider.dart` (lignes 9–14)
   - `lib/src/features/session_switch/application/session_switch_provider.dart` (lignes 10–15)
   - `lib/src/features/quick_menu/application/quick_menu_provider.dart` (lignes 8–13)
   Tous font `switch (ref.watch(modalProvider)) { final T m => m, _ => null }`.
2. **Navigation circulaire dupliquée** dans 5 modèles :
   - `power_menu_state.dart` (lignes 14–19)
   - `power_confirm_state.dart` (lignes 34–39)
   - `session_switch_state.dart` (lignes 35–40)
   - `options_menu_state.dart` (lignes 55–59)
   - `quick_menu_state.dart` (lignes 15–25, variante avec filtre `rowEnabled`)
3. **Incohérence d'égalité (`==` / `hashCode`)** :
   - `PowerMenuState`, `PowerConfirmState` et `QuickMenuState` implémentent `==` et `hashCode`.
   - `OptionsMenuState` et `SessionSwitchState` ne les implémentent **pas** (risque de rebuilds inutiles si un `select` retourne l'instance complète).
4. **Répétition dans `lib/src/app/shell/input/modal_input.dart`** :
   - `PowerMenuInput.handle` (20–41), `handleConfirm` (45–64), `OptionsMenuInput.handle` (81–106) et `SessionSwitchInput.handle` (130–152) répètent la même logique `up`/`down` → `modal.show(moved(±1))` + `sfx(move)` et `b` → `sfx(...)` + `modal.hide()`.

### Actions
1. Ajouter dans `lib/src/shared/modal/modal_provider.dart` (ou `shared/modal/modal_helpers.dart`) :
   - Un helper `T cycleChoice<T>(List<T> order, T current, int delta)` (et éventuellement une variante filtrée pour `QuickMenuState`).
   - Un helper `Provider<T?> modalSliceProvider<T extends LauncherModal>()` (facultatif : ne pas casser les noms existants `powerConfirmProvider`, `optionsMenuProvider`, `sessionSwitchProvider`).
2. Implémenter `==` et `hashCode` sur `OptionsMenuState` (`node`, `canClose`, `selected`, `detailsVisible`) et `SessionSwitchState` (`running`, `target`, `selected`).
3. Dans `modal_input.dart`, factoriser les deux micro-actions récurrentes sur `ShellInput` (ex. `moveModal(LauncherModal next)` et `closeModal(SoundEffect sfx)`) pour réduire le bruit des 4 `switch`.

### Réalisé
`cycleChoice` et `modalSliceProvider` (`modal_provider.dart`), `==`/`hashCode` sur `OptionsMenuState` et `SessionSwitchState`, `moveModal`/`closeModal` dans `ShellInput`. `QuickMenuState.moved` (filtre `rowEnabled`) et `powerMenuProvider`/`quickMenuProvider` (projection d'un champ) inchangés. Tests : `test/modal_helpers_test.dart`.

### Vérification
- Tests unitaires sur `cycleChoice` (wrap avant/arrière, liste à 1 élément).
- Tests d'égalité sur `OptionsMenuState` et `SessionSwitchState`.
- Vérifier que les sons restent identiques (`back` pour Power, `menuClose` pour Options et SessionSwitch — ne pas uniformiser un son par accident).

---

## [x] `D4` — Factoriser les `Notifier` abonnés à un `Stream`

### Constat vérifié
Trois providers portent exactement la même implémentation `Notifier` :
- `lib/src/providers/network_providers.dart` (lignes 32–42)
- `lib/src/providers/battery_providers.dart` (lignes 28–38)
- `lib/src/providers/controller_battery_providers.dart` (lignes 77–87)

Schéma répété 3 fois :
```dart
final subscription = ref.watch(portProvider).watch().listen((next) => state = next);
ref.onDispose(subscription.cancel);
return initialValue;
```

### Actions
1. **Coordination avec `R1` (`docs/archive/arch/08-riverpod-rebuilds.md`)** : profiter du passage en `autoDispose` pour remplacer ces 3 classes boilerplate par soit :
   - un `StreamProvider.autoDispose` (avec `valueOrNull ?? initial` côté consommateur si API Riverpod 3 adaptée), **ou**
   - un `StreamBinding` / factory partagée `listenToStream<T>` qui garde une valeur synchrone immédiate (plus simple pour les tests actuels qui lisent directement `NetworkStatus`, `BatteryStatus?`, `List<ControllerBattery>` sans `AsyncValue`).
2. Vérifier la gestion d'erreur de flux (aujourd'hui aucune callback `onError` n'est posée sur `.listen(...)`).

### Réalisé
Classe de base `StreamFollowingNotifier<T>` (`lib/src/providers/stream_notifier.dart`) : valeur synchrone initiale, annulation à la libération, `onError` posé (l'état précédent est conservé). Les 3 notifiers ne déclarent plus que `watchSource()` et `initial`.

### Vérification
- Comportement synchrone initial identique (`NetworkUnknown()`, `null`, `const []`).
- Annulation propre de la `StreamSubscription` quand la barre d'état / page Manettes est démontée.

---

## [x] `D5` — Factoriser l'enveloppe de route (`LauncherRouteScaffold`)

### Constat vérifié
Les trois écrans principaux répètent le même squelette :
- `lib/src/features/home/presentation/home_container.dart` (lignes 45–47)
- `lib/src/features/settings/presentation/settings_container.dart` (lignes 22–24)
- `lib/src/features/controllers/presentation/controllers_container.dart` (lignes 32–34)

```dart
return LauncherScopeHost(
  child: Scaffold(
    backgroundColor: ref.watch(themeProvider).colors.background,
    body: ...,
  ),
);
```
À noter : `ref.watch(themeProvider)` écoute tout le thème alors que seule la couleur de fond est utilisée (cf. `R7`).

### Actions
1. Introduire un petit widget `LauncherRouteScaffold({required Widget body})` dans `lib/src/shared/scope/launcher_scope.dart` (ou `shared/widgets/`), qui monte `LauncherScopeHost` + `Scaffold` avec `ref.watch(themeProvider.select((t) => t.colors.background))`.
2. Migrer `HomeContainer`, `SettingsContainer` et `ControllersContainer`.

### Réalisé
`LauncherRouteScaffold` (aujourd'hui `app/launcher_scope_host.dart`), utilisé par Home, Settings et Controllers.

### Vérification
- Un changement d'accent ou de métrique ne reconstruit plus inutilement le `Scaffold` racine des routes.

---

## [x] `D6` — Étendre l'hygiène `resolveAssetPath` / `Image.file` à tous les sites

### Constat vérifié
`resolveAssetPath` (`lib/src/shared/assets/asset_path.dart`) et le chargement `Image.file` + fallback sont appelés dans **5 endroits** :
- `lib/src/features/home/presentation/widgets/catalog_tile.dart` (lignes 175 et 236)
- `lib/src/features/overlay/presentation/overlay_menu.dart` (ligne 202)
- `lib/src/features/home/presentation/widgets/status_bar.dart` (ligne 159 — avatar du profil)
- `lib/src/features/home/presentation/home_screen.dart` (ligne 131 — fond d'écran)

### Actions
1. **Coordination avec `U3` (`docs/archive/arch/07-app-cards.md`)** : `U3` couvre déjà `AppArtwork` pour les tuiles, dossiers et `OverlayMenu`.
2. Compléter avec un petit widget réutilisable (ou option d'`AppArtwork`) pour :
   - l'avatar fichier dans `status_bar.dart` (résolution `assetsRoot`, `cacheWidth`, `errorBuilder` silencieux vers l'initiale) ;
   - le fond d'écran fichier dans `home_screen.dart` (résolution `assetsRoot`, `fit: BoxFit.cover`, `errorBuilder` vers le fond uni).

### Réalisé
`AppArtwork.path(path:, fallback:)` (largeur optionnelle : pleine taille si absente) sert l'avatar (`status_bar.dart`) et le fond d'écran (`home_screen.dart`).

### Vérification
- Plus aucun appel dispersé à `Image.file(File(resolveAssetPath(...)))` dans les features.
- Aucun crash ni icône cassée si un fichier d'avatar ou de fond disparaît.

---

## [x] `D7` — Remplacer le merge manuel de 112 lignes (`_mergeSettings`)

### Constat vérifié
Dans `lib/src/providers/config_providers.dart` (lignes 140–252), `_mergeSettings(base, current, next)` liste à la main **chaque champ** de `Settings` (36+ comparaisons ternaires avec `listChanged` / `setChanged`).
Risques avérés :
- Chaque ajout de champ dans `Settings` oblige à éditer `config_model.dart` (`fields`, `copyWith`, `==`, `hashCode`), le loader TOML **et** `_mergeSettings`. Un oubli produit un bug silencieux (exactement comme l'oubli de `settings.avatar` déjà repéré dans `homeSettingsProvider`, cf. `R2`).
- Cas particulier à préserver : `clearAvatar: next.avatar != base.avatar && next.avatar == null`.

### Actions
1. Avant de refactorer : lister et figer par test unitaire le comportement attendu de `_mergeSettings` (patch utilisateur concurrent vs reload disque).
2. Option pragmatique sans codegen :
   - Représenter un diff/patch minimal **par action de modification** (`SettingsPatch` ou `update((s) => ...)` appliqué sur la dernière config chargée **pendant** une écriture sérialisée), ce qui rend le merge 3-voies champ-par-champ inutile lorsque l'écriture part déjà d'un état à jour.
   - Sinon (si un reload externe peut vraiment arriver pendant un `save` asynchrone), déplacer `Settings.merge(base: ..., next: ...)` dans `config_model.dart` juste à côté de `copyWith` et ajouter un test qui parcourt la représentation sérialisée (`toToml`/map) pour détecter tout champ oublié.

### Vérification
- Un nouveau champ ajouté à `Settings` ne peut plus passer inaperçu en silence (test de non-oubli).
- Suppression d'avatar (`clearAvatar`) toujours fonctionnelle.

---

## Renvois vers les duplications déjà traitées dans `01`–`08`

Ne pas créer de tâches concurrentes pour :
- **`A4` (`docs/archive/arch/02-compositor-boot.md`)** : fermeture dupliquée `closeResources()` dans `compositor_providers.dart`.
- **`A6` (`docs/archive/arch/01-lifecycle.md`)** : parsing `/proc/.../stat` dupliqué dans `process_launcher.dart`.
- **`B2` / `B3` (`docs/archive/arch/01-lifecycle.md`)** : séquences de pause et teardown dupliquées dans `app_controller.dart`.
- **`U2` / `U3` (`docs/archive/arch/07-app-cards.md`)** : calcul du titre de tuile dupliqué entre `tile_row.dart`/`tile_grid.dart` et composant `AppArtwork`.
- **`R1` (`docs/archive/arch/08-riverpod-rebuilds.md`)** : cycle de vie `autoDispose` des providers pollers/stream.
