# Architecture — 04. Traductions & gestion des erreurs

Périmètre : messages utilisateur en anglais brut restants hors `AppStrings`.
Fichiers concernés :
- `lib/src/i18n/strings.dart`
- `lib/src/lifecycle/app_controller.dart` (à faire **après** `docs/archive/arch/01-lifecycle.md` Lot 2)
- `lib/src/features/settings/application/settings_actions.dart` (lignes 348–350, 383–385)
- `lib/src/features/catalog/application/catalog_organizer.dart`
- `lib/src/features/options/presentation/options_menu.dart`
- `lib/src/features/home/presentation/home_container.dart`

> **Validation (machine avec Flutter/Dart)** : `dart run tool/check.dart`.
> Ne pas exécuter en parallèle avec `01-lifecycle.md` Lot 2 ni avec `C5`
> (`settings_actions.dart`).

---

### [x] C1 — Passer les erreurs et libellés bruts restants par `AppStrings`
- **Références `TODO.md`** : lignes 29–34, 43–44, 52–61, 148–150.
- **Points à traiter** :
  1. (fait : `AppStrings.lifecycleError` traduit tous les messages d'`AppController`, test `test/lifecycle_error_strings_test.dart`) **Erreurs du cycle de vie (`AppController`)** : remplacer les chaînes anglaises brutes (`'An application is already active; ignoring launch.'`, `'Failed to spawn …'`, `'Could not …'`) par des erreurs typées ou codes/clés traduits côté UI (`ShellController` → `AppStrings`), sur le modèle déjà en place pour `ProcessLaunchException`. Pour le second `A` pendant un démarrage, traduire (« Démarrage en cours ») ou ignorer en silence.
  2. **`GameLibraryException` (`SettingsActions.addApplication` / `replaceApplicationFile`)** : traduire le message d'erreur avant `_fail(...)`.
  3. **Libellé du filtre (`home_container.dart`)** : sortir l'assemblage `‹ nom · N ›` du `select` de la vue vers un helper d'`AppStrings`.
  4. **Titres codés en dur** : dossiers de `catalog_organizer.dart` (« Applications », « Emulation ») et libellés de sources (« Steam », « Flatpak ») de `options_menu.dart` à faire passer par `strings.text`.
- **Action** :
  - Ajouter les clés FR/EN manquantes dans `lib/src/i18n/strings.dart`.
  - Conserver `AppController` indépendant de Flutter/`AppStrings` (il émet un type/code ou message neutre traduit au bord UI).
  - Cocher les entrées résolues dans `TODO.md`.
- **Vérification** : vérifier la parité FR/EN sur tous les nouveaux libellés et qu'aucun message d'erreur de test existant ne casse (adapter les assertions si elles vérifient un texte brut).

---

## À ne pas toucher ici
- Les messages techniques destinés aux logs (`developer.log`).
- L'architecture `AppStrings` elle-même (pas de passage à `arb`/`intl` demandé).
