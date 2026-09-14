# Plan d’intégration Moonlight

## Objectif

Afficher directement dans l’accueil du launcher les applications publiées par
Sunshine, sans coupler l’interface Flutter à Moonlight ou au protocole
GameStream.

Le launcher doit pouvoir, uniquement à la manette :

- découvrir un serveur Sunshine ;
- sélectionner et associer un hôte avec un PIN ;
- consulter ses applications ;
- afficher leurs illustrations ;
- choisir une application et un profil de streaming ;
- lancer et arrêter proprement une session Moonlight Embedded.

## État actuel

Les éléments suivants sont déjà présents :

- Moonlight Embedded 2.7.1 compilé localement dans `~/.local/` ;
- package Dart `packages/launcher_moonlight` ;
- construction des commandes `pair`, `unpair`, `list`, `stream` et `quit` ;
- profils vidéo prédéfinis ;
- persistance dans `~/.config/switch-launcher/moonlight.toml` ;
- découverte mDNS via Moonlight Embedded ;
- association par PIN depuis les Settings ;
- sélection de l’hôte et du profil vidéo ;
- goldens de la page Moonlight et de l’association.

Limites actuelles :

- `moonlight list` ne fournit que les noms des applications ;
- les identifiants GameStream et les illustrations ne sont pas exposés par la
  CLI ;
- l’application affichée dans les Settings est encore informative ;
- les applications Sunshine ne sont pas encore injectées dans l’accueil ;
- l’association en cours ne peut pas encore être annulée proprement.

## Architecture cible

```text
Sunshine
   │ GameStream HTTPS
   ▼
launcher-moonlight-helper (C, processus isolé)
   │ JSON + fichiers d’artwork
   ▼
launcher_moonlight (Dart, modèles et repository)
   │ catalogue agnostique
   ▼
switch_launcher (Riverpod)
   │
   ├── Settings > Moonlight
   └── Home
```

### Helper natif

Emplacement prévu :

```text
packages/launcher_moonlight_native/
├── CMakeLists.txt
├── LICENSE
├── include/
├── src/
└── test/
```

Le helper est un exécutable séparé et non une bibliothèque FFI afin de :

- protéger Flutter des crashs natifs ;
- éviter de bloquer l’isolate UI pendant les requêtes réseau ;
- fournir une CLI testable en SSH ;
- conserver une frontière JSON stable ;
- permettre l’arrêt forcé d’une opération bloquée.

Installation dans le bundle Linux :

```text
bundle/
├── switch_launcher
└── libexec/
    └── launcher-moonlight-helper
```

### Package Dart

`packages/launcher_moonlight` reste responsable de :

- lancer et superviser le helper ;
- décoder et valider le JSON ;
- exposer des erreurs typées ;
- gérer le cache des illustrations ;
- persister les hôtes, profils et sélections ;
- construire les commandes Moonlight Embedded.

### Modèle agnostique

Le Home ne doit connaître ni Sunshine, ni GameStream, ni le format de sortie du
helper. Une interface de catalogue commune sera introduite :

```dart
abstract interface class CatalogApplication {
  String get id;
  String get title;
  String? get subtitle;
  String? get badge;
  Uri? get artwork;
  ApplicationLaunchSpec get launchSpec;
}
```

Les applications TOML et Moonlight implémenteront cette même interface. La
présentation Home consommera uniquement `CatalogApplication`.

## Contrat CLI du helper

Toutes les commandes doivent produire du JSON sur `stdout`. Les diagnostics
vont sur `stderr` et un échec retourne un code non nul.

### Version

```bash
launcher-moonlight-helper version
```

```json
{"schema":1,"helper":"0.1.0","moonlight":"2.7.1"}
```

### Découverte

```bash
launcher-moonlight-helper discover
```

```json
{"schema":1,"hosts":[{"address":"192.168.1.20","name":"Gaming PC"}]}
```

### Applications

```bash
launcher-moonlight-helper apps --host 192.168.1.20
```

```json
{
  "schema": 1,
  "applications": [
    {
      "id": 123456,
      "title": "Steam Big Picture",
      "artwork": null
    }
  ]
}
```

### Illustration

```bash
launcher-moonlight-helper artwork \
  --host 192.168.1.20 \
  --app-id 123456 \
  --output /path/to/cache/123456.png
```

```json
{"schema":1,"appId":123456,"path":"/path/to/cache/123456.png"}
```

### Association

```bash
launcher-moonlight-helper pair --host 192.168.1.20 --pin 0427
```

```json
{"schema":1,"paired":true}
```

## Sources natives et licence

Moonlight Embedded et `libgamestream` sont sous GPLv3. Le helper lié à ces
sources sera donc placé sous GPLv3.

Règles :

- épingler les sources sur le tag `v2.7.1` et documenter leur origine ;
- conserver les notices de copyright et la licence GPLv3 ;
- isoler le code GPL dans le helper natif ;
- communiquer avec Flutter uniquement par processus et JSON ;
- ne pas copier de code Moonlight dans les packages Dart ;
- documenter la procédure de mise à jour de la version épinglée.

## Sécurité et données locales

- Les clés et certificats Moonlight restent dans le cache Moonlight standard.
- Aucun secret ne doit apparaître dans les logs ou dans `moonlight.toml`.
- Le PIN est transitoire et ne doit jamais être persisté.
- Les paramètres passés au helper utilisent une liste d’arguments, jamais un
  shell concaténé.
- Les fichiers d’artwork sont écrits atomiquement.
- Les réponses JSON ont une taille maximale et un numéro de schéma validé.
- Les processus de découverte, association et téléchargement ont un timeout et
  peuvent être annulés.

Chemins prévus :

```text
~/.config/switch-launcher/moonlight.toml
~/.cache/switch-launcher/moonlight/artwork/<host-id>/<app-id>.png
```

## Découpage des travaux

Chaque étape doit produire un commit autonome.

### Phase 1 — Helper natif minimal

- créer `packages/launcher_moonlight_native` ;
- intégrer les sources natives épinglées et leurs licences ;
- configurer CMake ;
- produire `version` et `apps --host` ;
- retourner ID et nom en JSON ;
- ajouter des tests du parseur et du contrat JSON.

Critère de fin : la liste structurée est obtenue sans parser la sortie texte de
`moonlight list`.

### Phase 2 — Illustrations

- implémenter l’appel GameStream `appasset` ;
- valider le type et la taille de la réponse ;
- écrire l’image atomiquement ;
- ajouter le cache par hôte et ID d’application ;
- fournir un placeholder lorsque l’asset est absent.

Critère de fin : chaque application expose un chemin d’artwork valide ou
`null`, sans faire échouer tout le catalogue.

### Phase 3 — Adaptateur Dart

- ajouter le client JSON du helper dans `launcher_moonlight` ;
- introduire le modèle d’application Moonlight ;
- ajouter résolution du binaire dans le bundle et en développement ;
- gérer timeout, annulation et erreurs typées ;
- tester avec un exécuteur injectable et des fixtures JSON.

Critère de fin : aucun parsing GameStream ou de sortie CLI ne se trouve dans
l’application Flutter.

### Phase 4 — Catalogue agnostique

- introduire `CatalogApplication` et `ApplicationLaunchSpec` ;
- adapter les entrées TOML existantes ;
- adapter les applications Moonlight ;
- fusionner les sources dans un provider de catalogue ;
- préserver les IDs uniques avec un namespace (`local:`, `moonlight:`).

Critère de fin : les widgets Home ne dépendent plus directement de
`MenuEntry`.

### Phase 5 — Home dynamique

- créer une section Moonlight à partir du catalogue distant ;
- afficher les artworks mis en cache ;
- conserver le placeholder en cas d’échec ;
- préserver le focus lors d’un rafraîchissement ;
- éviter de reconstruire les autres sections ;
- ajouter tests widget et goldens.

Critère de fin : les applications Sunshine sont navigables comme les
applications locales, sans traitement spécial dans les tuiles.

### Phase 6 — Settings complets

- rendre Application sélectionnable ;
- ajouter un rafraîchissement explicite du catalogue ;
- afficher l’état associé/non associé ;
- permettre l’annulation de l’association avec `B` ;
- ajouter un timeout et tuer le processus natif à l’annulation ;
- n’exposer codec, HDR ou audio que si leur usage manette est pertinent.

Critère de fin : aucune ligne sélectionnable ne doit être un mockup ou une
impasse de navigation.

### Phase 7 — Lancement et cycle de vie

- transformer `ApplicationLaunchSpec` en commande Moonlight Embedded ;
- utiliser le profil `realtime` ;
- transmettre le profil vidéo sélectionné ;
- gérer `Guide`, retour launcher et fermeture distante ;
- présenter les erreurs réseau par toast ;
- vérifier le comportement Sway et les workspaces.

Critère de fin : une application Sunshine peut être lancée depuis le Home,
quittée, puis relancée sans redémarrer le launcher.

### Phase 8 — Build et déploiement

- intégrer le helper au build CMake Linux ;
- copier le helper dans `bundle/libexec` ;
- embarquer ou installer ses bibliothèques avec un RPATH reproductible ;
- adapter `deploy/install.sh` ;
- documenter les dépendances Debian et la mise à jour Moonlight ;
- vérifier un build release propre sur Debian 12 x86-64.

Critère de fin : aucune compilation manuelle dans `/tmp` ou installation dans
`~/.local` n’est nécessaire sur la cible.

## Stratégie de tests

### Tests natifs

- génération JSON valide ;
- caractères spéciaux et UTF-8 dans les titres ;
- liste vide ;
- hôte non associé ou indisponible ;
- téléchargement d’asset incomplet ;
- timeout et annulation.

### Tests Dart

- validation du schéma JSON ;
- conversion vers le modèle agnostique ;
- cache présent, absent ou corrompu ;
- fusion catalogue local/Moonlight ;
- stabilité des IDs ;
- persistance TOML.

### Tests Flutter

- navigation Settings uniquement à la manette ;
- application informative ignorée tant qu’elle n’est pas disponible ;
- sélection et lancement depuis le Home ;
- maintien du focus après rafraîchissement ;
- goldens Settings, association et section Moonlight.

Commandes de validation :

```bash
export PATH="$HOME/flutter/bin:$PATH"

dart test packages/launcher_moonlight/test
flutter analyze
flutter test
flutter test --update-goldens test/screenshot_test.dart
flutter build linux --release
```

## Hors périmètre initial

- administration de Sunshine ;
- modification de ses commandes distantes ;
- saisie d’adresse IP avec un clavier virtuel ;
- prise en charge du cache privé de Moonlight Qt ;
- synchronisation cloud des profils ;
- base Hive ;
- plusieurs serveurs simultanément dans une même section.

Ces éléments pourront être réévalués après validation du flux complet sur la
machine cible.

## Définition globale de terminé

L’intégration est considérée terminée lorsque :

- le build embarque toutes les briques requises ;
- la découverte et l’association sont annulables ;
- les applications et images viennent du helper structuré ;
- le Home ne contient aucune logique Moonlight spécifique ;
- le lancement direct fonctionne avec le profil choisi ;
- tous les parcours sont réalisables à la manette ;
- les tests Dart, Flutter, natifs et goldens passent ;
- la licence et la procédure de mise à jour sont documentées.
