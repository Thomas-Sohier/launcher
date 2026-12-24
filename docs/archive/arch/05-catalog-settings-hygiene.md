# Architecture — 05. Hygiène catalogue, accueil & réglages

Tâches courtes, indépendantes et à faible risque issues de la lecture du code
et du backlog `TODO.md`.

> **Validation (machine avec Flutter/Dart)** : `dart run tool/check.dart`.
> Presque toutes parallélisables (sauf `C6` si des imports croisent les autres
> fichiers modifiés en même temps).

---

### [x] C3 — Déplacer `AllSoftwareFolder` dans les modèles catalogue
- **Fichiers** : `lib/src/features/home/models/focus_state.dart` (ligne 11), `lib/src/features/catalog/application/catalog_order.dart`, nouveau/existant modèle dans `lib/src/features/catalog/models/`.
- **Réf. `TODO.md`** : ligne 26.
- **Problème** : le modèle pur `focus_state.dart` importe la couche application `catalog_order.dart` uniquement pour `AllSoftwareFolder`.
- **Action** : déplacer `AllSoftwareFolder` dans `lib/src/features/catalog/models/` et mettre à jour les imports (`focus_state.dart`, `focus_provider.dart`, `catalog_order.dart`, tests).
- **Vérification** : `focus_state.dart` n'importe plus rien depuis `.../application/`.

### [x] C4 — Factoriser la liste du dock dans `dockProvider`
- **Fichiers** : `lib/src/features/home/models/dock_action.dart` (lignes 5–10), `lib/src/features/home/application/focus_provider.dart` (lignes 319–332).
- **Réf. `TODO.md`** : ligne 49.
- **Problème** : `dockProvider` retourne déjà `kDefaultDock` quand le bouton Bureau est absent, mais duplique en dur les 4 autres actions quand il insère `DockAction.desktop` avant `DockAction.power` (lignes 325–331).
- **Action** : dériver la liste étendue depuis `kDefaultDock` (ex. constante dérivée ou insertion avant `DockAction.power` en un seul point de vérité).
- **Vérification** : tests du dock inchangés (avec et sans bouton Bureau).

### [x] C5 — Nettoyer `favorite_entries` / `hidden_entries` dans `removeApplication`
- **Fichier** : `lib/src/features/settings/application/settings_actions.dart` (lignes 427–442, comparer avec `removeFromList` lignes 268–282).
- **Réf. `TODO.md`** : ligne 40.
- **Problème** : `removeApplication(id)` retire l'entrée des sections mais laisse son `id` dans `favoriteEntries` et `hiddenEntryIds` (contrairement à `removeFromList`).
- **Action** : retirer aussi `id` de `favoriteEntries` et `hiddenEntryIds` dans la même sauvegarde (ou atomiquement avec `saveSections` / `saveSettings` en vérifiant l'API de `configProvider.notifier` pour éviter deux écritures/toasts concurrents).
- **Vérification** : test unitaire supprimant une appli manuelle présente en favori et masquée ; les deux collections ne contiennent plus son `id`.

### [x] C6 — Renommer `GameFoldersPanel*` en navigateur de fichiers
- **Fichiers** : `lib/src/features/games/*` et tous les appelants (chercher via `rg 'GameFoldersPanel|game_folders_panel'`).
- **Réf. `TODO.md`** : ligne 47.
- **Problème** : le panneau sert aussi au choix d'image de profil (`pickPicture`) et d'exécutables/applications manuelles (`FolderPicker.application`).
- **Action** : renommage cohérent des fichiers, classes et providers (ex. `FileBrowser*` / `file_browser*`) + mise à jour de toutes les mentions dans `README.md`, `TODO.md`, `AGENTS.md`, `docs/`.
- **Vérification** : `rg 'GameFoldersPanel'` ne renvoie plus rien (hors note historique éventuelle) et `dart run tool/check.dart` passe.

### [x] C7 — Rendre la lecture `.desktop` injectable dans `manualEntry`
- **Fichier** : `lib/src/features/catalog/application/manual_application.dart` (lignes 33–45).
- **Réf. `TODO.md`** : ligne 45.
- **Problème** : `manualEntry` appelle directement `File(path).readAsString()` (ligne 41), sans injection possible.
- **Action** : ajouter un paramètre optionnel `Future<String> Function(String path)? readText` (par défaut `(path) => File(path).readAsString()`).
- **Vérification** : test unitaire de `manualEntry` sur un `.desktop` sans accès disque.

### [x] C8 — Rendre exhaustif le `switch` de `appSourceEnabled`
- **Fichier** : `lib/src/features/catalog/application/app_sources_provider.dart` (lignes 29–36).
- **Réf. `TODO.md`** : ligne 35.
- **Problème** : `_ => false` masque silencieusement toute nouvelle valeur de `CatalogSourceKind`.
- **Action** : vérifier toutes les valeurs de l'enum `CatalogSourceKind` et remplacer `_ => false` par des branches explicites (exhaustivité vérifiée par le compilateur Dart).
- **Vérification** : aucune branche wildcard `_` restante dans `appSourceEnabled`.

---

## À ne pas toucher ici
- Les `*_container.dart` (portent les `select` fins et gardent les vues testables).
- Les `ValueSet` / `ValueList` dans `lib/src/shared/collections/`.
- Les chantiers produit de `TODO.md` (clavier virtuel, extraction d'icônes `.exe`, dossiers imbriqués, etc.).
