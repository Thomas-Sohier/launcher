# Architecture — 02. Compositeurs & bootstrap

Périmètre : `lib/src/gamescope/gamescope_compositor.dart` (`271` lignes),
`lib/src/sway/sway_compositor.dart` (`118` lignes),
`lib/src/providers/compositor_providers.dart` (`276` lignes),
`lib/src/providers/bootstrap.dart` (`77` lignes).

> **Validation (machine avec Flutter/Dart)** : `dart run tool/check.dart`.
> Toutes les tâches ci-dessous sont **indépendantes** et parallélisables
> (grouper `A4 + A5` si confié à un seul agent).

---

### [x] A3 — Mettre en cache `_events` et corriger le XID qualifié dans `GamescopeCompositor`
- **Fichier** : `lib/src/gamescope/gamescope_compositor.dart` (lignes 78–110, 127–142, 229–233).
- **Problèmes** :
  1. Le getter `_events` crée un nouveau `StreamController<(int, X11Event)>.broadcast(...)` à **chaque accès**, ne le ferme jamais dans `onCancel` ni dans `close()`.
  2. Sur `GAMESCOPE_FOCUSED_WINDOW` (lignes 135–138), `orElse: () => focused.first` renvoie un XID **non qualifié** (session 0 implicite), même si la fenêtre focalisée vit sur le second Xwayland (`:N+1`). De plus, `known & _xidMask == focused.first` peut collisionner entre deux serveurs X.
- **Action** :
  - Mettre le `StreamController.broadcast` en cache dans un champ (créé une seule fois à la demande), annuler les subscriptions et fermer le controller dans `close()`.
  - Sur `GAMESCOPE_FOCUSED_WINDOW` : éviter de retomber silencieusement sur un XID session 0 non vérifié si aucun id qualifié ne correspond dans `_knownPids` (résoudre la session réelle ou documenter/gérer l'absence de correspondance et les collisions XID).
- **Vérification** : tests unitaires gamescope avec 2 fausses `X11Session` :
  - plusieurs accès à `onWindow` réutilisent le même flux sans fuite, et `close()` ferme le flux ;
  - `GAMESCOPE_FOCUSED_WINDOW` sur un XID inconnu / secondaire ne renvoie pas un faux id session 0 en silence.

### [x] A4 — Factoriser et rendre idempotent `closeResources()` dans `compositor_providers.dart`
- **Fichier** : `lib/src/providers/compositor_providers.dart` (lignes 69–81, 167–177, 95–97).
- **Problèmes** :
  1. La logique de fermeture (`controller?.dispose()` / `evt?.close()` / `cmd?.close()` / `x11Sessions`) est dupliquée entre `closeResources()` et le bloc `catch` (déjà noté dans `TODO.md` ligne 55).
  2. Pas de garde d'idempotence si `closeResources()` est appelé à la fois par le `catch`, `bootstrapCancellationProvider` et `ref.onDispose`.
  3. (Mineur) `io.FileSystemEntity.typeSync(path)` en ligne 96 : acceptable dans le provider de sélection, vérifier seulement si un test a besoin de l'injecter.
- **Action** :
  - Protéger `closeResources()` contre le double appel (ex. `Future<void>? closing;`).
  - Appeler `await closeResources()` dans le `catch` au lieu de dupliquer le bloc.
  - Cocher l'entrée correspondante dans `TODO.md`.
- **Vérification** : test d'échec de boot vérifiant que chaque ressource est fermée exactement une fois.

### [x] A5 — Remplacer `ref.watch` post-`await` par `ref.read` dans `bootstrap.dart`
- **Fichier** : `lib/src/providers/bootstrap.dart` (lignes 59–76).
- **Problème** : `_bootSequence` exécute `await ref.read(configProvider.future)` (ligne 63) puis `ref.watch(inputReadyProvider.future)` et `ref.watch(compositorBootProvider.future)` (lignes 73–74) dans un `FutureProvider`. Un `ref.watch` après `await` expose à des ré-exécutions/inconsistances Riverpod alors que le commentaire interdit explicitement de relancer le bootstrap après un changement de config.
- **Action** :
  - Remplacer les deux `ref.watch(...future)` par `ref.read(...future)`.
- **Vérification** : un changement sur `configProvider`, `inputReadyProvider` ou `compositorBootProvider` après le boot ne relance pas `bootstrapProvider`.

### [x] A8 — Citer et échapper `launcherAppId` dans les critères `SwayCompositor`
- **Fichier** : `lib/src/sway/sway_compositor.dart` (lignes 81–87).
- **Problème** : `'[app_id=${layout.launcherAppId}] focus'` interpole directement la valeur de config sans guillemets ni échappement. Un `launcherAppId` avec espace, crochet ou guillemet casserait la commande IPC Sway.
- **Action** :
  - Échapper `\` et `"` puis entourer de guillemets : `'[app_id="$escaped"] focus'` (vérifier les assertions exactes des tests Sway existants).
- **Vérification** : test unitaire couvrant un `app_id` simple et un `app_id` contenant espace/guillemet.

---

## À ne pas toucher ici
- La sélection unique `selectCompositorKind` dans `compositor_providers.dart`.
- La garde `if (!ref.mounted) return;` dans `bootstrap.dart`.
- Le mode dégradé sans compositeur (`CompositorBootFailure`) qui laisse le menu navigable.
- Ne jamais créer de vrai socket Unix dans les tests (`afunix.sys` sous Windows).
