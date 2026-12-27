# Guide du développeur

Comment le launcher est construit, et comment le modifier sans rien casser.

| Vous cherchez | Lisez |
|---|---|
| Ce que l'application doit faire | [regles-de-gestion.md](regles-de-gestion.md) |
| Le détail des écrans, du thème, du journal | [ui-architecture.md](ui-architecture.md) |
| Les packages natifs et d'entrée | [monorepo.md](monorepo.md) |
| Les séquences pause / reprise / fermeture | [SPEC.md](SPEC.md) §6 |
| Les commandes et conventions obligatoires | [AGENTS.md](../AGENTS.md) |

## 1. Démarrer

```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter pub get
flutter test                 # sans manette, sans Sway, sans console
dart run tool/check.dart     # format + analyse + tous les tests, C++ compris : avant un commit
```

Pour *voir* l'interface sans machine cible, regarder les images de
`test/goldens/`. Elles sont produites par `test/screenshot_test.dart` avec les
vrais widgets.

### Rechargement à chaud avec l'embedder natif

Depuis une session Wayland ou X11 (de préférence un Sway à part) :

```bash
dart run tool/build_embedder.dart --mode=debug
build/embedder/debug/bundle/switch_launcher_embedder
# la sortie donne : The Dart VM service is listening on http://127.0.0.1:PORT/JETON=/
flutter attach -d linux --debug-url=<cette adresse>   # dans un autre terminal
```

**r** recharge le code Dart modifié. Ajouter `-t <fichier>` à `flutter attach`
si le bundle a été construit avec `--target`. Le redémarrage à chaud (**R**) ne
rend pas la main avec l'application entière : relancer l'embedder. Une
modification de `native/embedder` ou des assets demande un nouveau build.

Par où entrer dans le code, dans cet ordre :

1. `lib/main.dart` : ce qui est monté, et quand ;
2. `lib/src/app/shell/shell_controller.dart` : où va chaque touche ;
3. `lib/src/lifecycle/app_controller.dart` : la vie d'une application lancée
   (menu Guide et menu rapide : `overlay_coordinator.dart`, à côté) ;
4. `lib/src/features/home/presentation/home_container.dart` : un écran complet.

## 2. Vue d'ensemble

```mermaid
flowchart TD
  M[Manette, clavier, tactile] --> S[ShellController]
  S -->|une surface par touche| I[HomeInput, OverlayInput, SettingsInput…]
  I -->|intentions| N[Notifiers Riverpod]
  I -->|lancer, reprendre, fermer| A[AppController]
  N --> W[Widgets]
  A -->|flux d'états| P[lifecycleSnapshotProvider]
  P --> W
  A -->|onState| F[SessionFollower]
  F --> H[Historique et profils de performance]
  N --> X[Ports]
  A --> X
  X --> L[Sway, gamescope, D-Bus, /sys…]
```

Quatre idées suffisent pour s'y retrouver :

- **Une touche ne modifie jamais un widget.** Elle passe par le shell, qui
  choisit *une* surface ; la surface appelle un notifier et joue un son.
- **Un widget ne connaît ni l'OS ni le compositeur.** Il lit des providers.
- **Tout ce qui touche au système est derrière un port** (`PowerPort`,
  `NetworkPort`…), choisi à un seul endroit : `lib/src/providers/`.
- **`AppController` n'est pas un notifier.** C'est une machine à états Dart
  pure, qui publie des flux. Riverpod l'observe, il ne le pilote pas.

### Démarrage

`main()` monte `LauncherApp`, qui attend `bootstrapProvider` : la configuration
d'abord, puis les entrées et le compositeur en parallèle, 5 s au plus. Un échec
affiche un écran de diagnostic. Un compositeur absent n'est pas un échec : le
launcher démarre, mais ne peut rien lancer.

## 3. Où vit chaque état

Avant d'ajouter un état, vérifier qu'il n'est pas déjà ici.

| État | Propriétaire | Durée de vie |
|---|---|---|
| Réglages, applications ajoutées | `configProvider` → `settingsProvider` | disque |
| Historique des lancements | `launchHistoryProvider` | disque |
| Profils de performance | `perfProfilesProvider` | disque |
| Page affichée | `shellControllerProvider` (`ShellMode`) | session |
| Curseur de l'accueil, dossier ouvert, filtre | `focusProvider` | session |
| Modale ouverte **et sa sélection** | `modalProvider` | tant qu'elle est ouverte |
| Ligne du menu Guide | `overlayProvider` | tant qu'il est ouvert |
| Position dans Paramètres | `settingsNavProvider`, `filePanelProvider` | session |
| Application en cours | `AppController` → `lifecycleSnapshotProvider` | session |
| Valeurs du menu rapide | `quickSettingsProvider`, `perfMenuProvider`, `connectivityProvider` | relues à chaque ouverture |
| Réseau, batteries | `networkStatusProvider`, `batteryStatusProvider`, `controllerBatteriesProvider` | tant qu'un widget les affiche |
| Message, indicateur de volume | `toastProvider`, `levelOsdProvider` | quelques secondes |

Les providers dérivés (`sectionsProvider`, `retainedSessionProvider`,
`homeLayoutProvider`, `statusBarPrefsProvider`…) **ne stockent rien** : ils
calculent. Ne jamais recopier leur valeur dans un notifier.

## 4. Écrire un widget qui ne se reconstruit pas pour rien

La machine cible est une console sur batterie qui fait tourner un jeu. Un
widget reconstruit inutilement ne se voit pas, il se paie.

### Règles

1. **Ne regarder que ce qu'on affiche.** `ref.watch(p.select((s) => s.champ))`,
   pas `ref.watch(p)`.
2. **Descendre l'abonnement.** Le conteneur ne regarde que la structure (quelles
   lignes existent) ; chaque ligne regarde sa propre valeur et si elle est
   sélectionnée.
3. **Un `select` doit rendre une valeur comparable** : un nombre, une enum, un
   record, une classe avec `==`. Une `List` ou une `Map` neuve est toujours
   « différente » : l'envelopper dans `ValueList`, `ValueSet` ou `ValueMap`.
4. **Un état a `==` et `hashCode`**, avec *tous* ses champs. Sinon, réécrire la
   même valeur reconstruit tout l'écran.
5. **Un besoin partiel = un petit type.** `HomeLayout` et `StatusBarPrefs` ne
   portent que les champs utiles. Ne pas renvoyer un `Settings` à moitié
   rempli : les autres champs liraient une valeur par défaut, sans erreur.

### Exemple : une liste avec un curseur

```dart
class MyMenu extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Ouvert ou fermé seulement : déplacer le curseur ne passe pas ici.
    final open = ref.watch(myMenuProvider.select((s) => s != null));
    if (!open) return const SizedBox.shrink();
    return ModalScope(
      builder: (context) => ModalPanel(
        body: [for (final row in MyRow.values) _Row(row)],
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row(this.row);
  final MyRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Seules l'ancienne et la nouvelle ligne se reconstruisent.
    final highlighted = ref.watch(
      myMenuProvider.select((s) => s?.selected == row),
    );
    return ModalMenuItem(label: '…', highlighted: highlighted);
  }
}
```

### Le vérifier par un test

`debugOnRebuildDirtyWidget` compte les reconstructions. Modèles à copier :
`test/modal_rebuild_test.dart`, `test/quick_menu_rebuild_test.dart`,
`test/home_rebuild_test.dart`, `test/settings_rebuild_test.dart`.

### Le mesurer dans la vraie application

```bash
dart run tool/rebuild_bench/run.dart            # tout le parcours
dart run tool/rebuild_bench/run.dart --no-build pages   # une partie, sans recompiler
```

Le banc compile le bundle debug de l'embedder natif (`native/embedder`, les
compteurs de reconstructions n'existant qu'en debug) et joue un parcours
(`home`, `pages`, `app`) dans des Sway sans écran : dossier personnel
temporaire, fausses applications (`foot`), manette simulée, aucun son. Pour
chaque action, il donne les widgets reconstruits, ceux dont le contenu n'a pas
changé (`unchanged`, les suspects) et le widget à l'origine. Il faut `sway`,
`foot`, un GPU accessible et de quoi compiler l'embedder (`cmake`, `ninja`, un
compilateur C++, les en-têtes Wayland, EGL, GLES et X11) ; le premier build
télécharge le moteur debug de Flutter dans `build/flutter_engine`. Il échoue si
le parcours n'est pas suivi (appli non lancée, page non ouverte), pas quand un
chiffre monte : les limites sont dans les tests ci-dessus. Le nombre d'images
(`frames`) suit l'horloge du moteur, pas celle du compositeur.

## 5. Pièges Riverpod déjà rencontrés

| Piège | Conséquence | À faire |
|---|---|---|
| Un `Provider` permanent qui regarde un provider `autoDispose` | Il le garde en vie : le réseau restait écouté après avoir quitté Paramètres | Le mettre aussi en `autoDispose` |
| Un `ref.listen` dans un provider que personne n'affiche | Riverpod 3 le met en pause : l'événement est manqué | S'abonner au flux Dart lui-même (`SessionFollower`, `ControllersErrorNotifier`) |
| Un texte relatif (« il y a 2 h ») calculé dans `build` | Il reste figé | `MinuteTicker` autour du texte seul |
| Un `Timer` + `setState` en haut d'un panneau | Tout le panneau se reconstruit à chaque tic | Isoler le texte qui change dans son widget |
| `ref.watch(settingsProvider)` entier | Le moindre réglage relance le calcul | `select` |
| `ref.watch` dans un gestionnaire de touche | Abonnement au mauvais endroit | `ref.read` |

Les providers sont **écrits à la main** : pas de génération de code.

## 6. Recettes

### Ajouter un réglage

1. Choisir sa classe dans `lib/src/config/` : un groupe de `Settings` (`user`,
   `home`, `statusBar`, `sources`, `sound`, `energy`, `eco`, `powerProfile`,
   `session`, un fichier chacun), ou `Settings` lui-même (`settings.dart`) s'il
   n'entre dans aucun. Dans cette classe : constructeur, champ, `fromMap` (avec
   sa valeur par défaut et ses bornes), `copyWith` et la liste `values`, dont
   découlent `==` et `hashCode`.
2. Sa clé dans `Settings.toMap` (`settings.dart`), à sa place dans l'ordre du
   fichier. `Settings.merge` s'appuie sur `toMap` : rien à y ajouter, mais
   `fromMap` doit rendre telle quelle toute valeur que l'interface peut écrire.
   **Un oubli dans `values` ou `toMap` ne provoque aucune erreur de
   compilation** : le réglage est juste sans effet immédiat ou perdu ;
   `test/settings_merge_test.dart` échoue tant que le champ n'a pas sa ligne
   dans `_fields` et sa place à chacun de ces endroits.
   `test/settings_toml_characterization_test.dart` fige la table `[settings]`
   écrite : y ajouter la nouvelle clé.
3. La ligne dans `features/settings/models/settings_schema.dart`.
4. Pour un interrupteur : un `RowToggle` dans la ligne du schéma. Pour une
   valeur à plusieurs choix : un `NumberEditor` ou un `ChoiceEditor` au même
   endroit. Pour une commande : l'action dans `SettingsRowAction` et
   `SettingsActions.execute`. Une ligne propre à certaines machines porte un
   prédicat `needs` sur `MachineCapabilities`.
5. S'il concerne l'accueil : `HomeLayout` ou `StatusBarPrefs`.
6. La traduction dans `i18n/strings.dart` (la clé est le texte anglais).
7. `config/config.example.toml`, le tableau de `README.md` et de `README.fr.md`,
   et un test.

### Ajouter une modale

1. Un état immuable `implements LauncherModal`, avec `moved` et `==`.
2. Un provider de lecture : `modalSliceProvider<MonEtat>()`.
3. Un widget sur le modèle du § 4, dans `ModalScope`.
4. Une classe `…Input` dans `app/shell/input/modal_input.dart`.
5. Un `case` dans `ShellController.navigate`, un autre dans `TouchRouter`.
6. Monter le widget : au-dessus de l'accueil, ou dans `GuideOverlayContent`.

### Ajouter une ligne au menu rapide

`QuickRow` et `QuickMachine.available` (`models/quick_menu_state.dart`), sa valeur
affichée (`quick_values.dart`), puis l'écriture dans `QuickMenuInput._adjust`.
Le profil manette s'écrit par `ControllerProfileEditor`
(`features/controllers/application/`), qui enregistre puis applique ; le
gyroscope en vigueur se lit avec `ControllerProfiles.gyroFor`.
Un réglage propre au jeu demande aussi un champ dans `GamePerfProfile` et son
application dans `PerfWriter.write`.

Une option de *Paramètres › Perfs & profils jeux › Graphismes* n'a rien à
écrire ici : le joueur l'ajoute avec **Y** dans le profil global (`QuickPin`).

### Ajouter un système graphique (génération d'images, upscaler…)

1. Le décrire dans `features/enhancements/models/<nom>.dart` : un `Enhancement`,
   ses textes d'aide et ses `EnhancementOption` (`live: true` si l'option change
   en jeu, `needs` si elle dépend d'une autre).
2. L'inscrire dans `kEnhancements` (`models/enhancement_catalog.dart`).
3. Écrire `application/linux_<nom>.dart`, une implémentation d'`EnhancementPort` :
   `status` (détecté ou non), `statusOf` (option qui demande un ajout),
   `obstacle` (pourquoi ce jeu ne peut pas), `prepare` (variables d'environnement ou commande
   enveloppante) et `update` (changement en jeu).
4. L'ajouter dans `platformEnhancements` (`providers/enhancement_providers.dart`),
   après ceux qui reconnaissent la commande s'il l'enveloppe.
5. Traduire ses textes (`test/enhancements_test.dart` signale les oublis),
   tester la commande et l'échec, compléter `README.md` et `README.fr.md`.

Les lignes des Paramètres, l'aide, le menu rapide, `config.toml` et le profil
par jeu suivent seuls.

### Ajouter une source d'applications

Une implémentation d'`AppSourcePort` dans `features/catalog/application/sources/`,
un `CatalogSourceKind`, sa catégorie dans `LibraryFilter.categoryOf`, et son
branchement dans `providers/app_source_providers.dart`.

### Ajouter une plateforme ou une capacité système

Suivre la checklist d'[AGENTS.md](../AGENTS.md) § Portabilité.

### Chercher un composant avant d'en écrire un

| Besoin | Composant (`packages/launcher_ui` sauf mention) |
|---|---|
| Panneau, dialogue de confirmation, ligne de menu | `modal_panel.dart` : `ModalScope`, `ModalPanel`, `ModalMenuItem`… |
| Fil d'Ariane d'une sous-page | `SettingsBreadcrumb` (`features/settings/presentation/grouped_list.dart`) |
| Cadre de sélection | `FocusFrame` |
| Rappels de boutons | `controller_hints.dart` |
| Ligne de réglage, interrupteur, curseur, segments, stepper, carte | `console_controls.dart` : `ConsoleActionRow`, `ConsoleToggleRow`, `ConsoleSliderCard`, `ConsoleSegmentedControl`, `ConsoleStepperRow`, `ConsoleCard` |
| Barre latérale et titres d'une page de réglages | `SidebarItem`, `SidebarSectionHeading`, `ConsoleSectionLabel` |
| Durées et courbes d'animation | `context.motion` (jamais de `Duration` écrite) |
| Entrée d'un contenu qui en remplace un autre | `ContentSwitcher` |
| Sortie en fondu d'une modale | `ModalPresence` |
| Pression et butée sur l'élément visé | `FocusFeedback` (voir `docs/ui-architecture.md` § Thème) |
| Batteries | `battery_indicators.dart` (`features/battery/presentation/`), `controller_battery_glyph.dart` (`features/controllers/presentation/`) |
| Heure ou durée qui avance | `MinuteTicker` (application, `shared/widgets/`) |
| Autre chose qui bouge sans fin | Le couper quand `FreezeScope.of(context)` est vrai (un jeu cache le launcher) |
| Image d'application avec repli | `AppArtwork` (application, `shared/widgets/`) |
| Élément touchable | `Touchable` |

Un composant utilisé par un seul écran reste dans cet écran.

## 7. Cycle de vie : ce qu'il faut savoir avant d'y toucher

`AppController` est la partie la plus délicate : une erreur peut laisser un jeu
gelé ou une manette confisquée.

- Les transitions permises sont dans `lifecycle_state.dart`. Une transition
  illégale lève `FsmError` : c'est voulu.
- **Après chaque `await`, revérifier que la session est toujours la même** : elle
  a pu se fermer entre-temps. `AppController` écrit `identical(_active, inst)`,
  `OverlayCoordinator` écrit `_isActive(inst)`. Ce dernier est aussi faux dès
  que la session est `stopped` ou `failed` : pendant son nettoyage, elle est
  encore `_active`. Après la fin, plus rien n'est écrit, affiché ni publié pour
  elle.
- Pendant un démarrage, vérifier aussi l'état `starting` : pendant la fermeture
  (**B**), la session est encore `_active`, en `stopping`.
- Un groupe qui disparaît pendant une transition est retenu. La session est
  nettoyée dès que l'état revient à `running` ou `paused`.
- Le menu Guide, le menu rapide et le retour au jeu sont dans
  `overlay_coordinator.dart`. `AppController` garde la session, les transitions
  et la fermeture. Le coordinateur les atteint par `OverlayHost` (session
  active, arrêt, pause, échec).
- Ce qui couvre le jeu est une seule valeur, `overlay_mode.dart` : rien, le
  menu rapide ou le Guide. Jamais les deux à la fois. Seul
  `OverlayCoordinator` l'écrit.
- L'ouverture du menu rapide n'est pas une opération Guide. Un appui Guide
  l'attend, puis reprend la fenêtre et la manette. Entre les deux, le mode
  `OverlayHandover` retient que la fenêtre est encore affichée.
- L'ordre compte : isoler la manette → noter la session sur disque → geler →
  afficher le menu. Au retour : cacher → réveiller → afficher le jeu → rendre la
  manette.
- Une fin de session subie suit l'un des trois scénarios de
  `session_cleanup.dart` :
  - `abortStartup` (démarrage raté) : arrête le processus. Ses échecs sont
    seulement journalisés.
  - `onNaturalExit` (le jeu s'est fermé seul) : efface la note, cache le menu et
    rend la manette. Ses échecs sont signalés.
  - `failActive` (échec en cours de session) : fait tout cela et arrête le
    processus. Seule une manette restée confisquée est signalée.
- Les trois finissent par `AppController._endSession`, qui oublie toujours la
  session. La fermeture demandée (`closeActive`) a sa propre suite d'étapes.
- Le lancement est dans `launch_pipeline.dart` : démarrer le processus,
  attendre la fenêtre, la présenter. Il rend un résultat ; `AppController`
  décide quoi faire. La session a pu changer entre les deux : revérifier avant
  d'agir.
- Après le démarrage, `window_tracker.dart` suit la fenêtre de la session : il
  la détache quand elle se ferme et adopte une fenêtre plus récente.
- La pause et la reprise sont dans `pause_controller.dart`. Il rend un
  résultat ; `AppController` décide quoi faire.
- Les transitions d'état passent toutes par `AppController._emit`, même celles
  demandées par `PauseController`. Le coordinateur n'en demande aucune
  lui-même : il passe par la pause, la reprise ou l'échec de session.
- Les tests n'utilisent ni vrai processus ni vrai compositeur : voir
  `test/support/lifecycle_fakes.dart`.

## 8. Tester

| Type | Exemple |
|---|---|
| Règle pure | `library_filter_test.dart`, `settings_merge_test.dart` |
| Navigation au bouton | `settings_navigation_test.dart`, `power_navigation_test.dart` |
| Cycle de vie avec des faux ports | `lifecycle_controller_test.dart` |
| Nombre de reconstructions | `modal_rebuild_test.dart` |
| Écoutes fermées quand elles ne servent plus | `provider_disposal_test.dart` |
| Rendu | `screenshot_test.dart` (images dans `test/goldens/`) |
| Navigation à la manette, écran par écran | `navigation_audit_test.dart` |
| Aucun style, longueur chiffrée ni calcul sur un rôle du thème dans un widget | `theme_debt_test.dart` |

- Un bug corrigé vient avec un test qui échouait avant. Vérifier qu'il teste la
  vraie donnée : un test du retrait d'application est resté vert malgré le bug,
  parce qu'il enregistrait `start` là où l'application enregistre
  `local:start`.
- Ne régénérer les images (`--update-goldens`) qu'après avoir voulu et regardé
  le changement.
- **Jamais de vrai socket Unix ni de D-Bus dans un test** (AGENTS.md).

Si `flutter test` se bloque sans rien afficher, le cache de compilation est
peut-être abîmé : supprimer `build/test_cache`, il est régénéré.

## 9. Avant de livrer

- [ ] `dart run tool/check.dart --goldens` passe (sans `--goldens`, les captures ne sont pas comparées).
- [ ] `pubspec.lock` n'a changé que si une dépendance a changé.
- [ ] Règle modifiée → `regles-de-gestion.md`. Usage modifié → `README.md` et `README.fr.md`.
- [ ] Ce qui reste à essayer sur la console est dans `TODO.md`.
