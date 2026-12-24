# Protocole IPC `switch-launcherd` (v1)

> **Client Dart pur** : `packages/launcher_daemon_client/`.
> **Serveur C++20** : `native/daemon/`.

`switch-launcherd` ne fait qu'une chose : dessiner le mini-OSD natif (volume,
luminosité, alerte batterie) par-dessus un jeu, sans réveiller Flutter. Le cycle
de vie des applications reste dans `AppController` (Dart).

`deploy/bazzite/start-embedder.sh` le lance avec
`--compositor none --socket $XDG_RUNTIME_DIR/switch-launcher/osd-<pid du script>.sock` et passe
ce chemin au front par `SWITCH_LAUNCHER_OSD_SOCK`. Sans cette variable, ou hors
Linux, le front garde son OSD Flutter (`UnsupportedNativeOsd`).

Le script et le binaire sont déployés séparément : le format de `hello` et
`showOsd` est figé par `test/native_osd_test.dart` et
`native/daemon/tests/protocol_test.cc`.

---

## 1. Ligne de commande

| Option | Effet |
|---|---|
| `--socket <chemin>` | Socket d'écoute (défaut `$XDG_RUNTIME_DIR/switch-launcher/daemon.sock`). |
| `--no-osd` | N'ouvre pas Wayland ; `showOsd` répond `shown: false`. |
| `--compositor none` | Sans effet. Le script continue de le passer pour qu'un ancien binaire ne prenne pas la main sur le compositeur et la manette. Toute autre valeur est refusée. |
| `-h`, `--help` | Aide. |

---

## 2. Transport et framing

Socket Unix de flux (`AF_UNIX`, `SOCK_STREAM`), répertoire `0700`, fichier
`0600`. Chaque message est une trame préfixée par sa longueur :

```text
+-------------------------------+----------------------------------------+
| length : uint32_t big-endian  | payload : UTF-8 JSON (length octets)   |
| (4 octets)                    | (1 <= length <= 65 536 octets)         |
+-------------------------------+----------------------------------------+
```

Le payload est un objet JSON en UTF-8. Une longueur nulle ou supérieure à
64 Kio, un JSON invalide ou trop imbriqué (environ 64 niveaux), ferme la
connexion. Un daemon antérieur acceptait 1 Mio ; aucun message réel
n'approche 64 Kio. Une trame peut arriver en
plusieurs lectures, et plusieurs trames en une seule.

---

## 3. Enveloppes

Requête (front → daemon), `id` strictement positif et monotone :

```json
{"id":1,"cmd":"hello","params":{"protocolVersion":1,"clientName":"switch_launcher_osd"}}
```

Réponse (daemon → front), avec le même `id` :

```json
{"id":2,"ok":true,"result":{"shown":true}}
{"error":{"code":"invalid_request","message":"Unknown OsdKind: x"},"id":2,"ok":false}
```

Le daemon n'envoie aucun message non sollicité. Le client ignore les messages
`{"event": …}` qu'un binaire plus ancien émet encore. Les champs inconnus sont
ignorés.

---

## 4. Commandes

| Commande | `params` | `result` |
|---|---|---|
| `hello` | `protocolVersion` (`int`), `clientName?` (`string`) | `protocolVersion` (`int`), `osd` (`{available, visible}`) |
| `showOsd` | `kind` (`volume\|brightness\|battery\|toast\|info\|error`), `level?` (`int`), `text?` (`string`), `severity?` (`string`), `durationMs?` (`int` ≥ 0) | `shown` (`bool`) |

`shown: false` (ou une erreur) fait retomber le front sur son OSD Flutter.

Durées par défaut : 1,5 s pour le volume et la luminosité (coin haut gauche),
4 s pour les autres types (bas centre).

---

## 5. Erreurs

| Code | Émis par | Signification |
|---|---|---|
| `invalid_request` | daemon | Champ manquant ou de type invalide. |
| `unsupported_command` | daemon | Commande inconnue. |
| `incompatible_version` | daemon | `protocolVersion` refusée lors du `hello`. |
| `timeout` | client | Pas de réponse dans le délai (5 s). |
| `io_error` | client | Écriture impossible. |
| `disconnected` | client | Connexion perdue avant la réponse. |
| `framing_error` | client | Trame ou JSON invalide reçu. |
| `disposed` | client | Client fermé avant la réponse. |

Le client ne se reconnecte pas de lui-même : l'appel d'OSD suivant ouvre une
nouvelle connexion (`DaemonNativeOsd`).

---

## 6. Règle de test

Aucun test Dart n'ouvre de vrai socket `AF_UNIX` (voir
`test/support/no_unix_sockets.dart` et `AGENTS.md`) : ils injectent un
`DaemonTransport` en mémoire.
