# Plan actualisé — Menu Guide flottant sous Sway

## 1. Objectif, périmètre et exclusions

Créer un menu affichable avec le binding Guide configuré dans l’app, **au-dessus du programme plein écran, sans changer de workspace à l’ouverture**.

### Décisions utilisateur intégrées

| Action / contexte | Comportement attendu |
|---|---|
| Guide pendant une application | Ouvrir le menu flottant. |
| Guide/B dans le menu | Fermer le menu et revenir au programme. |
| Application locale `pausable` | Pause à l’ouverture, reprise au retour au programme. |
| Moonlight | Ne jamais suspendre le client avec `SIGSTOP`. |
| « Retour au stream » | Fermer le menu, rétablir focus et entrées. |
| « Déconnecter et revenir à l’accueil » | Fermer proprement l’application et le stream, puis revenir à l’accueil. |
| Paramètres | Conserver l’accès depuis le menu. |
| Retour accueil sans fermeture | Conserver l’application active et permettre d’y revenir. |
| Entrées pendant le menu | Aucune interaction de navigation transmise à l’hôte distant. |
| Compatibilité | Version Flutter minimale plus récente et dépendance `gtk-layer-shell` acceptées. |
| Priorité | **Prouver la faisabilité**, avant les optimisations. |

La reconnexion ultérieure à Moonlight ne constitue pas une reprise mémoire du client ni une garantie de reprise exacte du jeu distant.

### Architecture retenue pour le prototype

**Deux vues Flutter partageant un moteur, avec une fenêtre GTK `layer-shell` de couche `overlay` pour le menu.**

- Sway assure la superposition au-dessus du fullscreen.
- Un seul `ProviderScope`, un seul contrôleur métier et un seul lecteur input.
- Le menu appelle les intentions du launcher directement.
- Le pont natif ne gère que les fenêtres, leur visibilité et le focus.

Une fenêtre flottante classique ou un simple plugin multi-window ne garantit pas cette superposition.

**Exclusions :** multi-applications concurrentes, pause réelle du jeu distant, capture vidéo comme fond, refonte générale du launcher, daemon supplémentaire ou proxy input complet sans nécessité démontrée. Aucun commit ni déploiement automatique.

## 2. État observé, fichiers et symboles concernés

Inspection en lecture seule ; aucun fichier modifié ni test exécuté.

| Fichier / symbole | Observation |
|---|---|
| `lib/src/lifecycle/app_controller.dart` — `handleGuide`, `pause`, `resume`, `closeActive` | Pause et menu impliquent actuellement un retour au workspace launcher. `resume()` ne fonctionne que pour un processus `paused`. |
| `lib/src/features/catalog/application/catalog_provider.dart` — `moonlightCatalogProvider` | Moonlight utilise `AppProfile.realtime` et **`GuideAction.close`** : Guide ferme actuellement le client. |
| `lib/src/app/shell/shell_controller.dart` | Centralise navigation et actions. Bloque la navigation d’accueil lorsqu’une application reste active, même après un retour volontaire. |
| `lib/src/app/shell/shell_mode.dart` | Seulement `home`, `settings`, `controllers` ; pas de distinction explicite entre programme au premier plan et accueil avec session conservée. |
| `lib/src/features/overlay/` | Menu existant avec Reprendre/Quitter/Paramètres, sélection simple et libellé « En pause » systématique. |
| `lib/src/features/home/presentation/home_container.dart` | Overlay intégré dans le `Stack` de l’accueil, pas dans une fenêtre distincte. |
| `lib/main.dart` | Démarrage mono-vue avec `runApp`. |
| `linux/runner/my_application.cc` | Une fenêtre GTK et un `FlView`, fond opaque ; affichage automatique au premier frame. |
| `packages/launcher_input/lib/src/input_service.dart` | Contrat input sans mécanisme d’exclusivité. |
| `packages/launcher_input_linux/lib/src/{input_isolate,linux_input_service}.dart` | Lecture passive et commandes par isolate, sans blocage du forwarding Moonlight. |
| `packages/launcher_linux_ffi/lib/src/evdev.dart` | `open/read/poll/close` disponibles ; pas de grab ni de remise à zéro de l’état distant. |
| `packages/launcher_moonlight/lib/src/{moonlight_command,moonlight_profile}.dart` | `quit`, `stream`, option `-quitappafter` activée par défaut ; aucune commande de pause dynamique des entrées. |

Le SDK local précédemment inspecté indique Flutter **3.47.3** ; ses headers exposent `fl_view_new_for_engine()` et `fl_view_get_id()`. Le framework fournit `runWidget`, `View` et `ViewCollection`. **L’association de ces API avec `gtk-layer-shell` reste à valider en conditions réelles.**

Le helper `packages/launcher_moonlight_native/` est un processus d’intégration `libgamestream`, pas un contrôleur existant du forwarding des entrées du client de streaming.

Documentation concernée : `README.md`, `docs/SPEC.md` §§3–7, 10 et annexe A, `docs/linux-runner-patch.md`, `AGENTS.md`.

## 3. Questions restantes et hypothèses à valider explicitement

Les choix principaux sont actés. Restent quelques précisions de sémantique et deux inconnues techniques.

### Précisions fonctionnelles

- **Portée de « fermer l’app » :** confirmer seulement si nécessaire qu’il s’agit aussi du jeu/application sur l’hôte, et pas uniquement du client Moonlight local. La différence est importante avec `-quitappafter` et `moonlight quit`. Ne pas ajouter une fermeture distante destructive par interprétation implicite.
- **Accueil et Paramètres avec session conservée — hypothèse proposée :**
  - application locale déjà pausée : reste pausée ;
  - Moonlight : stream maintenu, entrées distantes bloquées ;
  - une action visible « Reprendre » permet de retourner à la session ;
  - quitter Paramètres revient au contexte d’origine ;
  - aucune deuxième application ne démarre tant que la première subsiste.
- **Binding d’ouverture :** l’interdiction vise au minimum les interactions pendant le menu. Si le geste Guide lui-même doit également ne jamais atteindre l’hôte, il faut filtrer avant sa reconnaissance ; un grab déclenché après détection ne peut pas retirer un événement déjà transmis.

### Inconnues techniques bloquant la livraison

1. La vue Flutter secondaire peut-elle être composée, masquée et réaffichée correctement en `layer-shell` sur la cible ?
2. Peut-on bloquer **toutes les voies d’entrée utilisées par Moonlight**, sans touches/axes restant actifs sur l’hôte ?

Un simple changement de focus ou une écoute evdev passive ne satisfait pas la deuxième exigence.

## 4. Étapes numérotées, petites et vérifiables

### 1. Formaliser le contrat des actions et des transitions

**Fichiers :** `docs/SPEC.md`, `README.md`.

Consigner la matrice de la section 1, les hypothèses validées et la distinction :

- menu fermé / ouvert ;
- programme au premier plan / accueil / paramètres ;
- processus en cours / pausé / en fermeture.

Actualiser la règle historique « input toujours passif » : une isolation pendant l’interface locale devient nécessaire.

**Vérification :** chaque action dispose d’un état final et d’une politique input explicites.

### 2. Prototyper la fenêtre au-dessus d’un fullscreen

**Fichiers :**

- `linux/runner/my_application.cc`
- nouveaux `linux/runner/guide_window.{h,cc}`
- `linux/CMakeLists.txt`, `linux/runner/CMakeLists.txt`
- prototype `lib/src/app/launcher_views.dart`
- `pubspec.yaml`

Créer la fenêtre `layer-shell` avant sa réalisation GTK, en couche `overlay`, sans réserver d’espace. Héberger un `FlView` lié au moteur existant.

Tester transparence, focus clavier, écran sélectionné, première image, masquage et réouverture. Empêcher le callback du premier frame d’afficher involontairement le menu.

**Vérification sur Sway :** menu réellement visible au-dessus du programme fullscreen, sans déplacement de workspace.

**Point d’arrêt :** en cas d’incompatibilité, présenter les résultats avant de choisir GTK natif ou un deuxième moteur.

### 3. Prototyper l’isolation input avec le vrai Moonlight

**Fichiers concernés selon le résultat :**

- `packages/launcher_input/lib/src/input_service.dart` ou nouveau contrat de capacité dédié ;
- `packages/launcher_input_linux/lib/src/{input_isolate,linux_input_service}.dart` ;
- `packages/launcher_linux_ffi/lib/src/evdev.dart`.

Identifier les sources réellement utilisées : evdev, SDL, périphériques joystick/hidraw, clavier et souris.

Tester d’abord la solution la plus simple compatible avec ce backend, notamment une capture temporaire des périphériques concernés. Ne pas considérer `EVIOCGRAB` comme une garantie universelle :

- événements antérieurs déjà en file ;
- état distant d’un bouton maintenu ;
- sticks et gâchettes non neutres ;
- chemins d’entrée alternatifs ;
- périphériques branchés pendant le menu.

L’acquisition doit être **acquittée avant de rendre le menu interactif**. Prévoir une neutralisation de l’état précédemment transmis et une reprise sans rejouer les gestes du menu.

Si le client ne permet pas cette isolation proprement, faire valider une intégration ciblée dans Moonlight ; ne pas prétendre que le helper actuel peut contrôler son input.

**Vérification sur l’hôte :** aucune interaction pendant le menu, aucun bouton bloqué après retour.

### 4. Intégrer l’hébergement multi-vues sans doubler les services

**Fichiers :** `lib/main.dart`, `lib/src/app/launcher_views.dart`, nouveau service de fenêtre et providers associés.

Passer à `runWidget` et des `View` identifiées explicitement, sous un `ProviderScope` commun. Garder uniques :

- bootstrap ;
- connexion Sway ;
- `AppController` ;
- lecteur input ;
- enregistrement des plugins du moteur.

Conserver une présentation mono-vue testable sans Linux. Réutiliser la surface du menu, sans recréer le moteur à chaque Guide.

**Vérification :** ouverture du menu sans redémarrage des services ni duplication d’événements.

### 5. Ajouter l’orchestration session/interface/input

**Fichiers :**

- `lib/src/lifecycle/{app_controller,lifecycle_ports}.dart`
- `lib/src/providers/{shell_controller,sway_providers}.dart`
- `lib/src/app/shell/shell_mode.dart`
- `lib/src/features/overlay/application/overlay_provider.dart`

Introduire une coordination minimale, avec ports simulables pour présentation et isolation input.

Séquence d’ouverture :

1. réserver la transition ;
2. acquérir l’isolation et stabiliser les entrées ;
3. persister puis suspendre seulement une application `pausable` ;
4. afficher le menu ;
5. accepter la navigation locale.

Séquence de retour :

1. bloquer les nouvelles actions locales ;
2. masquer le menu ;
3. restaurer workspace/focus et reprendre si nécessaire ;
4. rétablir les entrées après traitement des boutons encore maintenus.

Conserver l’isolation pendant Accueil/Paramètres si Moonlight fonctionne encore. Ignorer doubles appuis et réponses tardives visant une ancienne session.

**Gestion d’erreur :** ne jamais laisser un menu interactif prétendument isolé si l’isolation a échoué ; restaurer un état sûr. Ne pas terminer une application saine pour une simple erreur d’affichage.

### 6. Adapter Guide et la fermeture Moonlight

**Fichiers :**

- `lib/src/features/catalog/{models/catalog_application,application/catalog_provider}.dart`
- `lib/src/config/{config_model,config_loader}.dart`
- `config/config.example.toml`
- `lib/src/lifecycle/{app_controller,process_launcher}.dart`
- package `launcher_moonlight` si nécessaire.

Ajouter une action Guide explicite d’ouverture du menu et l’utiliser pour le catalogue Moonlight. Préserver la lecture des anciennes configurations sans réinterpréter silencieusement `close`.

Implémenter la fermeture selon la sémantique confirmée :

- arrêt gracieux du client/stream ;
- fermeture distante si explicitement demandée ;
- timeout puis secours forcé clairement signalé ;
- nettoyage de session après vérification ;
- retour accueil.

Ne pas assimiler fin du PID local à confirmation de fermeture de l’application distante. Conserver les informations de session nécessaires aux actions, indépendamment des changements ultérieurs de paramètres.

**Vérification :** fermeture et reconnexion ultérieure fonctionnent ; aucun `SIGSTOP` n’est envoyé à Moonlight.

### 7. Adapter l’UI, les Paramètres et la reprise depuis l’accueil

**Fichiers :**

- `lib/src/features/overlay/{models,application,presentation}/`
- `lib/src/features/home/presentation/home_container.dart`
- `lib/src/app/shell/shell_controller.dart`
- `lib/src/i18n/strings.dart`

Menu proposé :

- Reprendre / Retour au stream ;
- Quitter / Déconnecter et revenir à l’accueil ;
- Retour à l’accueil sans fermeture ;
- Paramètres.

Réutiliser le composant Flutter existant, sans rendre l’accueil derrière dans la surface système. Ne pas afficher « En pause » pour Moonlight.

Ajouter à l’accueil un accès clair à la session conservée. Corriger le blocage actuel de sa navigation. Conserver le binding appris et le mode diagnostic manette.

**Vérification :** parcours entièrement manette, sans seconde application accidentelle.

### 8. Finaliser les tests et la documentation native

**Fichiers :** tests ci-dessous, `AGENTS.md`, `README.md`, `docs/linux-runner-patch.md`, `pubspec.yaml`.

Documenter le minimum Flutter effectivement validé, la dépendance `gtk-layer-shell`, la reconstruction du runner et les limites du backend Moonlight supporté.

Pas d’optimisation prématurée : relever simplement les coûts constatés et les éventuels défauts visibles.

## 5. Critères d’acceptation et tests précis

### Tests headless

Compléter :

- `test/lifecycle_controller_test.dart` : pause locale, absence de suspension Moonlight, erreurs, doubles appuis, sorties naturelles ;
- `test/moonlight_pipeline_test.dart` : action Guide et paramètres de fermeture ;
- `test/config_test.dart` : parsing, round-trip et compatibilité ;
- `test/keyboard_navigation_test.dart`, `test/settings_navigation_test.dart` : retour au contexte d’origine ;
- `test/bootstrap_test.dart`, `test/home_rebuild_test.dart` : services uniques et absence de reconstruction inutile ;
- nouveaux tests de coordination Guide et de présentation du menu ;
- tests des packages input : acquisition/libération, échec partiel, hotplug, timeout, arrêt du service, état maintenu.

Vérifier notamment l’ordre **isolation acquise → menu interactif**, et le maintien de l’isolation à l’accueil avec stream actif.

```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter pub get
flutter analyze
flutter test test/lifecycle_controller_test.dart test/moonlight_pipeline_test.dart test/config_test.dart
dart run tool/check.dart
flutter test
```

Ces tests vérifient les contrats et transitions, **pas l’absence réelle de forwarding réseau**.

### Captures Flutter

Étendre `test/screenshot_test.dart` :

- menu application locale pausée ;
- menu Moonlight actif ;
- accueil avec session conservée ;
- retour depuis Paramètres ;
- petit écran, titre long et état d’erreur.

Lors d’une mise à jour volontaire des références :

```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter test --update-goldens test/screenshot_test.dart
flutter test test/screenshot_test.dart
```

**Lire les PNG générés avec l’outil de lecture**, notamment les captures accueil et overlay listées dans `AGENTS.md`, puis les nouvelles variantes. Un golden ne valide pas la transparence entre applications.

### Build natif

```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter build linux --release
```

## 6. Risques, compatibilité et vérifications manuelles sur la cible

### Conditions nécessaires à la livraison

- Overlay visible sur fullscreen Wayland et XWayland, sans changement de workspace.
- Guide/B fonctionnels avec le binding appris.
- Aucune interaction transmise à l’hôte pendant menu, Paramètres ou accueil avec stream conservé.
- Aucune touche ni axe bloqué après retour.
- Fermeture propre et reconnexion testées.
- Récupération après crash d’une application locale pausée conservée.

### Matrice manuelle

Tester sur Debian 12/Sway avec Moonlight réel :

- bouton maintenu avant Guide, stick incliné, gâchette pressée ;
- combo/appui long, appuis rapides Guide/A/B ;
- clavier, souris et toutes les manettes accessibles au client ;
- branchement d’un périphérique pendant le menu ;
- changement d’hôte/profil dans Paramètres pendant une session ;
- perte réseau, sortie naturelle du client, erreur de fermeture distante ;
- crash launcher/isolate input et libération des ressources ;
- changement de résolution, scale et débranchement HDMI.

La fermeture d’un processus libère ses descripteurs, mais la mort isolée d’un isolate ne doit pas être supposée libérer automatiquement des ressources natives : prévoir un nettoyage explicite ou une récupération contrôlée.

Une surface layer-shell n’est pas un conteneur Sway ordinaire. Une sortie Moonlight contournant le compositeur reste incompatible.

**Performance :** relever latence d’ouverture, mémoire et fluidité, sans seuil bloquant initial. Vérifier surtout absence de rendu continu menu masqué et de dégradation évidente du stream.

## 7. Consignes de passage de relais

- Rester sur **`main`** et préserver les modifications existantes.
- Ne lancer ni commit ni déploiement automatiques.
- Traiter d’abord les **deux preuves de faisabilité : superposition et isolation input**.
- Ne pas livrer un menu visuellement fonctionnel qui continue à piloter l’hôte.
- Garder le launcher comme source de vérité ; aucun cycle de vie autonome dans la fenêtre native.
- Faire préciser uniquement les ambiguïtés restantes, sans rouvrir les choix déjà acceptés.
- Rapporter séparément modifications réalisées, tests exécutés, captures lues, build natif et validations Sway/manette.
- En cas d’échec d’un prototype, documenter la limite avant d’élargir l’architecture.
