# Architecture — 01. Cycle de vie & processus

Périmètre : `lib/src/lifecycle/app_controller.dart` (`1 170` lignes),
`lib/src/lifecycle/process_launcher.dart` (`454` lignes),
`lib/src/lifecycle/lifecycle_ports.dart`.

> **Validation (machine avec Flutter/Dart)** : `dart run tool/check.dart`.
> Respecter `strict-casts` et `AGENTS.md` (contrats `*Port`, pas de
> `Platform.is…` hors `providers/`, effets de bord injectés, pas de vrai
> socket Unix en test sous Windows).

## Ordre d'exécution recommandé

1. **Parallèle possible** : `A1 + A2` (sur `app_controller.dart`) en même temps que `A6` (sur `process_launcher.dart`).
2. **Séquentiel** sur `app_controller.dart` : `B1 → B2 → B3 → B4`.
3. **Parallèle** avec `B1–B4` : partie `ProcessLauncher` / `lifecycle_ports.dart` de `B5` (branchement dans `app_controller.dart` après `B4`).

---

## Lot 1 — Correctifs rapides

### [x] A1 — Arrêter le polling de `presentLauncher()` après `dispose()`
- **Fichier** : `lib/src/lifecycle/app_controller.dart` (lignes 850–867).
- **Problème** : la boucle `while (_active == null)` ne vérifie pas `_disposed`. Si le contrôleur est détruit pendant le boot, elle continue d'appeler `_returnToLauncher()` et d'émettre sur `_errorCtrl` jusqu'à 15 s (avec `_errorCtrl` potentiellement déjà fermé).
- **Action** :
  - Tester `while (!_disposed && _active == null)`.
  - Re-vérifier `_disposed` avant `_errorCtrl.add(...)`.
- **Vérification** : test unitaire où `dispose()` est appelé pendant un `CompositorException` sur `showLauncher()` ; la future se termine rapidement sans appeler `showLauncher()` indéfiniment ni lever `Bad state: Cannot add new events after calling close`.

### [x] A2 — Supprimer l'effet de bord de `_veiled` + publier l'état Guide en erreur
- **Fichier** : `lib/src/lifecycle/app_controller.dart` (lignes 69–80, 777, 1053–1054, 1118).
- **Problèmes** :
  1. Le getter `bool get _veiled` mute `_veil = false` pendant une lecture de `snapshot` (effet de bord dans un getter, sensible à l'ordre d'observation).
  2. `_restoreInputAfterGuideFailure()` (ligne 1053) passe `_guideState = GuideSessionState.error` sans appeler `_publishGuideState(inst)`.
  3. `_handleNaturalExit()` (ligne 777) remet `_guideState = GuideSessionState.closed` juste avant `_finalize(inst)` qui le fait déjà (ligne 1118).
- **Action** :
  - Rendre `_veiled` pur (expression booléenne sans mutation) et mettre `_veil = false` explicitement aux transitions concernées (ouverture Guide, ouverture menu rapide, sortie/échec).
  - Appeler `_publishGuideState(inst)` à la ligne 1053.
  - Ne remettre `_guideState = GuideSessionState.closed` qu'à un seul endroit (`_finalize(inst)` ou publication explicite avant `_finalize`).
- **Vérification** : `snapshot.launching` passe à `false` dès l'ouverture du Guide, du menu rapide ou en fin de vie ; un subscriber `onState` voit bien `GuideSessionState.error` après un échec d'affichage Guide.

### [x] A6 — Unifier le parsing `/proc/<pid>/stat` et borner les accès dans `ProcessLauncher`
- **Fichier** : `lib/src/lifecycle/process_launcher.dart` (lignes 114–144, 168–209, 418–431).
- **Problèmes** :
  1. `_readStartTime` (ligne 116) et `_readPgid` (ligne 129) codent `'/proc/$pid/stat'` en dur au lieu d'utiliser `_procRoot`, ce qui casse la testabilité sur un faux arbre `/proc`.
  2. `groupPids` (ligne 201) code `Directory('/proc')` en dur au lieu de réutiliser `_pids()` / `_procRoot`.
  3. `_stat()` (ligne 421) ne vérifie pas `closeIndex < 0` avant `stat.substring(closeIndex + 2)` ni `fields.length > 1` avant `fields[1]`.
  4. `pidInGroup()` (ligne 191) lit `fields[2]` sans vérifier `fields.length > 2`.
  5. Le parsing de `/proc/<pid>/stat` est dupliqué à 5 endroits.
- **Action** :
  - Extraire une fonction privée unique `_parseStat(String content)` retournant `({int parent, int pgid, int? startTime})?` avec vérifications `closeIndex < 0`, `closeIndex + 2 <= content.length` et longueurs de `fields`.
  - Remplacer les 5 parsers par `_readStatSync(int pid)` / `_readStat(int pid)` utilisant `_procRoot`.
  - Remplacer la boucle `Directory('/proc')` de `groupPids()` par `_pids()`.
- **Vérification** : tests unitaires sur un faux `_procRoot` avec : (a) `stat` valide, (b) `stat` tronqué ou sans `)`, (c) nom de commande contenant des parenthèses `(foo) (bar)`.

---

## Lot 2 — Simplification du cœur

Objectif : réduire la taille et la complexité d'`AppController` sans casser les garanties existantes (single-flight Guide, isolation avant `show()`, neutralité avant `release()`, vérification d'identité à la récupération).

### [x] B1 — Extraire un coordinateur d'isolation d'entrée / opérations Guide
- **Fichiers** : `lib/src/lifecycle/app_controller.dart` (lignes 49–59, 318–452, 561–581, 663–668, 939–987) + nouveau helper interne (ex. `lib/src/lifecycle/guide_input_coordinator.dart`).
- **Problèmes** :
  1. `_inputIsolationHeld`, `_inputIsolationGeneration`, `_guideState`, `_guideOperation` et `_launchReserved` sont des drapeaux ad-hoc éparpillés dans `AppController`.
  2. **Perte silencieuse de demandes** : `closeActive()` (lignes 664–668), `retainSessionAtLauncher()` (lignes 410–414) et `returnToSession()` (lignes 562–566) font `await current; return;` — un appui arrivé pendant une opération Guide en vol est abandonné après attente.
- **Action** :
  - Extraire un helper cohésif portant : (a) état et génération d'isolation (`acquire`, `release`, timeout, garde-fou idempotent), (b) sérialisation (`runSingleFlight` vs `runAfterCurrent`).
  - Expliciter la politique : `openGuideMenu()` reste single-flight (ignore un double appui Guide), tandis que `closeActive()` s'exécute après l'opération en cours (si l'instance est encore active).
  - Conserver `AppController` comme façade publique et source unique de `LifecycleState`.
- **Vérification** : test enchaînant `openGuideMenu()` puis `closeActive()` avant complétion du premier future — la fermeture s'exécute bien juste après l'ouverture.

### [x] B2 — Unifier la séquence de mise en pause (`pause()` et `_pauseForGuide()`)
- **Fichier** : `lib/src/lifecycle/app_controller.dart` (lignes 514–554, 989–1006).
- **Problème** : deux implémentations parallèles de `pausing → _persistPaused → stopGroup → groupAlive → _returnToLauncher → paused`. En cas d'échec de `stopGroup`, `pause()` appelle `_pausedStore.clear()` (ligne 529) alors que `_pauseForGuide()` appelle directement `_failActive()` (nettoyage asynchrone après `terminateGroup`).
- **Action** :
  - Extraire `Future<bool> _pauseGroup(AppInstance inst, {required String context})` avec politique unique (nettoyage de `_pausedStore` si `stopGroup` échoue, même garde `groupAlive`).
  - `pause()` ajoute uniquement `_signalCtrl.add(ControllerSignal.pausedOverlay)`.
- **Vérification** : tests des 4 chemins d'échec (persistance, `stopGroup` false/throw, `!groupAlive`, `_returnToLauncher` throw) via les deux points d'entrée.

### [x] B3 — Unifier le nettoyage de fin de session (teardown)
- **Fichier** : `lib/src/lifecycle/app_controller.dart` (lignes 263–285, 704–729, 756–779, 1061–1102).
- **Problème** : `_failStartup`, `closeActive`, `_handleNaturalExit` et `_failActive` répètent le même enchaînement `try/catch` (`_guideWindow?.hide()`, `_process.terminateGroup()`, `_clearPersisted()`, `_returnToLauncher()`, `_releaseInputIsolation()`, `_finalize()`).
- **Action** :
  - Extraire un helper unique `_teardown(AppInstance inst, {required bool terminate, required bool clearPersisted, required bool hideGuide, required bool releaseIsolation, required ControllerSignal signal})` qui capture/rapporte chaque erreur sans court-circuiter les étapes suivantes, puis appelle `_finalize(inst)` et émet `signal`.
  - Préserver la règle volontaire de `closeActive()` : ne pas tuer un processus sain si masquer le Guide échoue avant la fermeture.
- **Vérification** : un échec de `hide()` ou `showLauncher()` n'empêche jamais la libération de l'isolation d'entrée ni le reset de `_active`.

### [x] B4 — Rendre `_awaitWindow()` réellement réactif et scoper son `Completer`
- **Fichier** : `lib/src/lifecycle/app_controller.dart` (lignes 44, 211–261, 803–828).
- **Problèmes** :
  1. `_awaitWindow()` teste `_windowCompleter!.isCompleted` **avant** `await Future.delayed(150ms)` (lignes 238–244) : un événement arrivé 1 ms après le test attend quand même 149 ms.
  2. La vérification initiale (ligne 220) ne passe que `{inst.pid}` alors que la boucle passe `windowPids(inst.pgid, tree: inst.tree)..add(inst.pid)`. Les fenêtres déjà créées par un enfant / namespace PID au premier instant sont manquées.
  3. `_windowCompleter` est un champ unique de classe au lieu d'être scopé à l'appel actif.
- **Action** :
  - Utiliser `windowPids` dès la vérification initiale.
  - À chaque tour, attendre le premier arrivé entre `completer.future` et un délai de 150 ms (`Timer` annulé dans `finally` pour éviter les timers résiduels).
  - Scoper le completer / callback à l'instance en cours (`inst`) et nettoyer la référence dans `_failStartup`.
- **Vérification** : test où `onWindow` émet la fenêtre 5 ms après le début de `_awaitWindow()` ; retour immédiat sans dormir 150 ms.

### [~] B5 (ProcessLauncher fait ; reste le branchement `app_controller.dart`) — Ajouter l'annulation à `_launchSteamGame()` (attente de 3 min)
- **Fichiers** : `lib/src/lifecycle/process_launcher.dart` (lignes 263–299), `lib/src/lifecycle/lifecycle_ports.dart`, `lib/src/lifecycle/app_controller.dart`.
- **Problème** : `_launchSteamGame()` boucle jusqu'à `steamStartTimeout` (3 min par défaut) sans annulation si l'utilisateur annule ou si `AppController.dispose()` est appelé (voir `TODO.md` ligne 21).
- **Action** :
  - Ajouter un callback/jeton d'annulation optionnel (`bool Function()? isCancelled`) compatible avec `ProcessPort` (ou une exception `ProcessLaunchCancelledException`).
  - Tester `isCancelled` à chaque itération dans `_launchSteamGame()` et relier à `_disposed` côté `AppController`.
  - Mettre à jour `TODO.md` sur le point correspondant.
- **Vérification** : test avec faux `_procRoot` et faux `startDetached` qui annule après 2 tours ; sortie immédiate sans atteindre le timeout.

---

## À ne pas toucher ici
- La politique de récupération d'orphelins par `startTimeTicks` (sûreté anti-réutilisation de PID).
- Le choix de `setsid` / groupe de processus et le suivi par arbre de `reaper` pour Steam.
