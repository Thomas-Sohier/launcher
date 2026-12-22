# Protocole IPC `switch-launcherd` (v1)

> **Statut** : Spécification v1 (Tâche **D1.1** de `docs/plan/handheld_lowlevel_rework.md`).
> **Client Dart pur** : `packages/launcher_daemon_client/`.
> **Serveur C++20** : `native/daemon/` (Vague D2).

Ce protocole relie le front de présentation Flutter (`switch_launcher` / `switch_launcher_embedder`) au daemon système `switch-launcherd`. Il permet au daemon de conserver le cycle de vie des applications, l'isolation d'entrées et les mini-OSD indépendamment du processus graphique.

---

## 1. Transport et découverte du socket

- **Type** : socket Unix de flux (`AF_UNIX`, `SOCK_STREAM`).
- **Chemin par défaut** : `$XDG_RUNTIME_DIR/switch-launcher/daemon.sock`.
- **Surcharge** : variable d'environnement `SWITCH_LAUNCHER_DAEMON_SOCK` (chemin absolu du socket).
- **Permissions** : répertoire `0700`, fichier socket `0600` (utilisateur courant uniquement).
- **Plateformes sans `AF_UNIX`** (ex. Windows) : `UnixSocketDaemonTransport` lève `UnsupportedError` ; le front bascule sur le contrôleur intégré (`AppController`).
- **Déconnexion du front** : le daemon maintient la session active et la machine à états intactes. À la reconnexion, le front envoie `hello` pour récupérer l'état complet courant.

---

## 2. Framing binaire

Chaque message circule dans une trame binaire préfixée par sa longueur :

```text
+-------------------------------+----------------------------------------+
| length : uint32_t big-endian  | payload : UTF-8 JSON (length octets)   |
| (4 octets)                    | (1 <= length <= 1 048 576 octets)      |
+-------------------------------+----------------------------------------+
```

Règles strictes :

1. `length` est encodé en big-endian (network byte order), non signé sur 32 bits.
2. Taille maximale du payload : **1 MiB** (`1 048 576` octets).
3. Une longueur égale à `0` ou strictement supérieure à `1 048 576` est une erreur de protocole (`DaemonFramingException`) : le récepteur ferme la connexion.
4. Le payload doit être un UTF-8 valide encodant un **objet JSON** (`{...}`).
5. Le flux pouvant fragmenter une trame sur plusieurs lectures ou coller plusieurs trames en une seule lecture, le décodeur tamponne les octets jusqu'à disposer d'une trame complète.

---

## 3. Enveloppes JSON

Trois types de messages partagent ce framing.

### 3.1 Requête (Front → Daemon)

```json
{
  "id": 1,
  "cmd": "launch",
  "params": { ... }
}
```

- `id` : entier strictement positif (`>= 1`), monotone côté client, permettant de multiplexer plusieurs requêtes simultanées.
- `cmd` : nom exact de la commande (chaîne UTF-8).
- `params` : objet JSON (optionnel côté fil ; traité comme `{}` s'il est absent).

### 3.2 Réponse (Daemon → Front)

Succès :

```json
{
  "id": 1,
  "ok": true,
  "result": { ... }
}
```

Erreur :

```json
{
  "id": 1,
  "ok": false,
  "error": {
    "code": "invalid_state",
    "message": "Cannot pause while stopping"
  }
}
```

- `id` : recopié depuis la requête correspondante.
- `ok` : booléen obligatoire.
- `result` : objet JSON présent quand `ok == true` (traité comme `{}` s'il est absent).
- `error` : objet obligatoire quand `ok == false`, contenant `code` (chaîne stable) et `message` (chaîne technique destinée au journal).

### 3.3 Événement (Daemon → Front)

Message non sollicité, sans `id` :

```json
{
  "event": "snapshot",
  "data": { ... }
}
```

- `event` : nom de l'événement.
- `data` : objet JSON (traité comme `{}` s'il est absent).

---

## 4. Codes d'erreur normalisés

| Code | Signification |
|---|---|
| `invalid_request` | Champ manquant, type invalide ou paramètre hors bornes. |
| `unsupported_command` | Commande inconnue de cette version du daemon. |
| `incompatible_version` | `protocolVersion` refusée lors du `hello`. |
| `invalid_state` | Action incompatible avec l'état courant de la FSM. |
| `not_found` | Ressource ou session absente. |
| `busy` | Une opération concurrente occupe déjà la ressource. |
| `timeout` | Délai dépassé côté daemon ou côté client. |
| `io_error` | Erreur système (socket, process, cgroup, compositeur). |
| `permission_denied` | Droit insuffisant pour exécuter la commande. |
| `disconnected` | Connexion perdue côté client avant réception de la réponse. |
| `framing_error` | Trame binaire ou JSON invalide reçu du serveur. |
| `disposed` | Client fermé avant réception de la réponse. |
| `internal_error` | Erreur interne inattendue du daemon. |

---

## 5. Versionnement

- Version actuelle du protocole : **`1`** (`kDaemonProtocolVersion = 1`).
- Le client ouvre toute session (et toute reconnexion) par la commande `hello`.
- Si le serveur ne supporte pas la version demandée, il répond `ok: false` avec `code: "incompatible_version"`.
- Des champs supplémentaires inconnus dans `params`, `result` ou `data` doivent être ignorés pour préserver la compatibilité ascendante mineure.

---

## 6. Commandes v1 (Front → Daemon)

| Commande | `params` | `result` | Rôle |
|---|---|---|---|
| `hello` | `protocolVersion` (`int`), `clientName?` (`string`), `clientVersion?` (`string`) | `protocolVersion` (`int`), `snapshot` (`Snapshot`), `activeApp?` (`object`), `osd?` (`object`), `inputState?` (`object`), `capabilities` (`object`) | Négocie la version et retourne l'état complet courant. |
| `launch` | `id` (`string`), `title` (`string`), `spec` (`ApplicationLaunchSpec`) | `accepted` (`bool`) | Lance une application (sans shell). |
| `cancelPendingLaunch` | `{}` | `cancelled` (`bool`) | Annule un lancement tant que le processus n'est pas suivi. |
| `guide` | `{}` | `{}` | Bascule le menu Guide (pause/ouverture selon `guideAction`). |
| `openGuideMenu` | `{}` | `{}` | Ouvre explicitement le menu Guide. |
| `retainAtLauncher` | `{}` | `{}` | Retourne à l'accueil en conservant l'application active (en pause). |
| `returnToSession` | `{}` | `{}` | Reprend l'application conservée et lui rend le premier plan. |
| `closeActive` | `{}` | `{}` | Ferme proprement l'application active (`SIGTERM` → `SIGKILL` / `cgroup.kill`). |
| `openQuickMenu` | `{}` | `{}` | Ouvre le menu rapide au-dessus de l'écran courant. |
| `closeQuickMenu` | `{}` | `{}` | Ferme le menu rapide et rend la main. |
| `setVolume` | `percent?` (`int` 0..100), `delta?` (`int`), `muted?` (`bool`) | `percent` (`int`), `muted?` (`bool`) | Ajuste le volume système (et déclenche l'OSD si applicable). |
| `setBrightness` | `percent?` (`int` 0..100), `delta?` (`int`) | `percent` (`int`) | Ajuste la luminosité écran (et déclenche l'OSD si applicable). |
| `showOsd` | `kind` (`volume\|brightness\|battery\|toast\|info\|error`), `level?` (`int`), `text?` (`string`), `severity?` (`string`), `durationMs?` (`int`) | `shown` (`bool`) | Affiche un mini-OSD natif (volume, luminosité, alerte batterie, toast). |
| `updateOptions` | `launchTimeoutMs?` (`int`), `closeTimeoutMs?` (`int`), `isolationTimeoutMs?` (`int`), `steamWindowTimeoutMs?` (`int`), `closeSteamAfterGame?` (`bool`) | `updated` (`bool`) | Met à jour les délais et options du cycle de vie. |
| `wakeDisplay` | `{}` | `{}` | Réveille l'affichage (sortie d'extinction écran / DPMS). |
| `presentLauncher` | `{}` | `{}` | Place le front du launcher au premier plan côté compositeur. |

### 6.1 Schéma `spec` (`launch`)

Correspond à `ApplicationLaunchSpec` côté Dart :

```json
{
  "executable": "/usr/bin/retroarch",
  "arguments": ["-f"],
  "cwd": "/home/user",
  "fullscreen": true,
  "profile": "pausable",
  "guideAction": "pauseMenu",
  "steamAppId": null,
  "environment": { "MANGOHUD": "1" },
  "processTree": false,
  "wrapper": []
}
```

- `profile` : `"pausable"` | `"realtime"` | `"background"`.
- `guideAction` : `"pauseMenu"` | `"openMenu"` | `"background"` | `"disconnect"` | `"close"`.
- `steamAppId` : `int` ou `null`.
- `environment` : objet `string -> string`.
- `wrapper` : liste de chaînes exécutées avant le programme (ex. Steam).

### 6.2 Schéma `snapshot` (`hello.result.snapshot` et événement `snapshot`)

Correspond à `LifecycleSnapshot` côté Dart :

```json
{
  "state": "paused",
  "applicationId": "steam:480430",
  "title": "Prey",
  "guideState": "open",
  "inputIsolationState": "acquired",
  "inputIsolationGeneration": 3,
  "launching": false,
  "applicationInFront": true,
  "quickMenuOpen": false
}
```

- `state` : `"stopped"` | `"starting"` | `"running"` | `"pausing"` | `"paused"` | `"resuming"` | `"stopping"` | `"failed"`.
- `guideState` : `"closed"` | `"acquiring"` | `"open"` | `"retained"` | `"returning"` | `"error"`.
- `inputIsolationState` : `"released"` | `"acquiring"` | `"acquired"` | `"releasing"` | `"failed"`.
- `inputIsolationGeneration` : entier `>= 0`.
- `launching` : booléen (voile de lancement actif).
- `applicationInFront` : booléen (compositeur affiche l'application au premier plan).
- `quickMenuOpen` : booléen (optionnel, défaut `false`).

---

## 7. Événements v1 (Daemon → Front)

| Événement | `data` | Rôle |
|---|---|---|
| `snapshot` | Schéma § 6.2 | Émis **uniquement sur changement réel** de l'état de cycle de vie. |
| `signal` | `signal` (`home\|guideMenu\|pausedOverlay\|launching\|error`) | Signal de navigation interne correspondant à `ControllerSignal`. |
| `error` | `kind` (`LifecycleErrorKind`), `title` (`string`), `detail` (`string`) | Erreur de cycle de vie destinée à l'UI (le détail technique va au journal). |
| `nav` | `key` (`NavKey`), `pressed` (`bool`) | Touche manette normalisée. **En jeu, aucun événement `nav` n'est émis** pour éviter de réveiller Flutter. |
| `guidePressed` | `pressed` (`bool`, défaut `true`) | Appui matériel sur le bouton Guide (après filtrage daemon). |
| `quickMenuPressed` | `pressed` (`bool`, défaut `true`) | Appui matériel sur le bouton Menu rapide. |
| `activity` | `kind` (`string`), `source?` (`string`), `timestampMs?` (`int`) | Notification légère d'activité (sans transférer les entrées brutes du jeu). |

Valeurs de `signal` :
`"home"`, `"guideMenu"`, `"pausedOverlay"`, `"launching"`, `"error"`.

Valeurs de `kind` (`error`) :
`"launchFailed"`, `"noWindow"`, `"steamElsewhere"`, `"steamNotStarted"`,
`"alreadyRunning"`, `"guideUnavailable"`, `"quickMenuUnavailable"`,
`"quickMenuStuck"`, `"retainFailed"`, `"returnFailed"`, `"pauseFailed"`,
`"closeFailed"`, `"appStopped"`, `"followFailed"`, `"displayFailed"`,
`"cleanupFailed"`, `"inputStuck"`, `"homeUnavailable"`, `"pausedSessionLost"`,
`"pausedSessionResumed"`.

Valeurs de `key` (`nav`) :
`"up"`, `"down"`, `"left"`, `"right"`, `"a"`, `"b"`, `"x"`, `"y"`, `"l"`, `"r"`,
`"plus"`, `"minus"`, `"quickMenu"`, `"volumeUp"`, `"volumeDown"`, `"power"`.

---

## 8. Reconnexion et résilience

1. Lorsqu'une connexion est perdue, le client échoue toutes les requêtes en attente avec `code: "disconnected"`, réinitialise son décodeur de trames et planifie une reconnexion avec backoff exponentiel borné (ex. `200 ms` → `5 s`).
2. Dès que le transport est rétabli, le backoff est remis à zéro et le client exécute `onConnected` (typiquement un nouveau `hello`).
3. Pendant un jeu au premier plan sans menu ouvert, le daemon ne relaie pas les événements `nav` sur le socket : le front reste silencieux à 0 % CPU.
4. En cas d'appel `dispose()`, le client annule tout timer de reconnexion, ferme le transport actif, échoue les requêtes restantes avec `code: "disposed"` et ferme ses flux broadcast.

---

## 9. Règle de test

Aucun test unitaire Dart ne doit ouvrir de vrai socket `AF_UNIX` (voir `test/support/no_unix_sockets.dart` et `AGENTS.md`). Les tests de `packages/launcher_daemon_client/` injectent un `DaemonTransport` en mémoire (`MemoryDaemonTransport`).
