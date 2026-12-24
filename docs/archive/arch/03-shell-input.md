# Architecture — 03. Shell & routage des entrées

Périmètre : `lib/src/app/shell/shell_controller.dart` (`406` lignes).

> **Validation (machine avec Flutter/Dart)** : `dart run tool/check.dart`.
> Les deux tâches modifient le même fichier : les confier au **même agent**
> (`A7` puis `C2`).

---

### [x] A7 — Supprimer le toast prématuré et en double dans `ShellController._onLearned`
- **Fichiers** : `lib/src/app/shell/shell_controller.dart` (lignes 397–404), référence : `lib/src/features/settings/application/settings_actions.dart` (lignes 233–264).
- **Problème** :
  - `ShellController._onLearned` appelle `_feedback.say('Guide button reassigned.')` **avant** que `learnGuide(learned)` ne soit terminé (ligne 400, texte anglais brut).
  - Or `SettingsActions.learnGuide(learned)` délègue à `_persistLearned(...)`, qui émet **déjà** `_toast(_strings.labelled('Guide set to', learned.describe()))` en cas de succès (ligne 256) et `_fail(_strings.labelled('Guide learned but could not be saved', error))` en cas d'échec (ligne 258).
  - Résultat : double toast + faux succès en anglais si la sauvegarde échoue.
- **Action** :
  - Retirer `_feedback.say('Guide button reassigned.');` de `ShellController._onLearned` et laisser `SettingsActions.learnGuide(learned)` émettre l'unique toast localisé selon le résultat réel.
- **Vérification** : test unitaire de `_onLearned` depuis `ShellMode.controllers` vérifiant qu'un seul toast est émis (succès traduit, ou erreur traduite si `saveGuideBinding` lève).

### [x] C2 — Factoriser le gating de surface et le cas `QuickMenuState`
- **Fichier** : `lib/src/app/shell/shell_controller.dart` (lignes 90–100, 176–216, 254–293).
- **Problème** :
  1. Les gardes `guideState == GuideSessionState.acquiring || guideState == GuideSessionState.returning` et `state == ShellMode.home && overlay == null && guideState != GuideSessionState.retained && state.isActive == true` sont dupliquées entre `navigate()` et `_select()`.
  2. Le cas spécial de fermeture de `QuickMenuState` (appeler `_quickMenu.close()` plutôt que `_modal.hide()`) est répété entre `input.onGuide` (lignes 91–97) et `navigate()` (lignes 182–190).
- **Action** :
  - Extraire de petits helpers privés lisibles : `_isLifecycleTransitioning(AppController?)`, `_isHomeBlockedByActiveApp(AppController?, Object? overlay)` et `_dismissModal()`.
  - Ne pas modifier la hiérarchie modale stricte (`QuickMenu` / `Power` / `Options` / `SessionSwitch` → overlay Guide → page active).
- **Vérification** : toutes les suites de tests d'entrée shell/navigation/tactile existantes restent inchangées et vertes.

---

## À ne pas toucher ici
- Le découpage en classes par surface dans `lib/src/app/shell/input/`.
- L'emplacement unique des modales (`shared/modal/modal_provider.dart`).
- Le routage manette hors focus Flutter (requis par evdev et la seconde `FlutterView` du Guide).
