# Plan d’implémentation — dossiers du catalogue

## Objectif

Permettre à l’utilisateur de choisir, depuis les Settings et uniquement à la
manette, quelles sources d’applications sont regroupées dans des dossiers sur
le Home.

Sources initiales :

- applications du PC local ;
- applications Moonlight publiées par Sunshine.

Le modèle doit rester agnostique afin d’accepter plus tard des dossiers
personnalisés mélangeant plusieurs sources.

> **État** — le plan est réalisé : configuration, modèle `CatalogNode` /
> `CatalogFolder`, `CatalogOrganizer`, navigation par `folderPath`, tuile
> dossier. La partie **présentation** (§Interface Home) est faite aussi : un
> dossier ouvert est une grille de deux rangées (`tile_grid.dart`) et le pied
> de page porte le fil d’Ariane (`Accueil › PC local`). Restent les dossiers
> imbriqués et les goldens des quatre organisations (§Étape 6), non produits.

## Comportement attendu

Le réglage « Organisation en dossiers » propose quatre choix :

| Choix | Applications locales | Applications Moonlight |
|---|---|---|
| Aucun | visibles directement | visibles directement |
| PC local | dans « PC local » | visibles directement |
| Moonlight | visibles directement | dans « Moonlight » |
| Les deux | dans « PC local » | dans « Moonlight » |

Règles :

- un dossier vide n’est pas affiché ;
- un dossier contenant une seule application reste un dossier ;
- `A` ouvre le dossier sélectionné ;
- `B` revient au niveau principal ;
- le dernier élément sélectionné est mémorisé pour chaque niveau ;
- un rafraîchissement préserve le focus à partir de l’ID stable ;
- les tuiles d’applications gardent exactement le même rendu et lancement,
  qu’elles soient à la racine ou dans un dossier ;
- une erreur Moonlight n’empêche pas l’affichage du catalogue local.

## Configuration

Le choix est persisté dans `config.toml` :

```toml
[settings]
folder_sources = ["local", "moonlight"]
```

Valeurs initialement reconnues :

- `local` ;
- `moonlight`.

Correspondance UI :

```text
[]                     → Aucun
["local"]              → PC local
["moonlight"]          → Moonlight
["local", "moonlight"] → Les deux
```

Le champ absent équivaut à une liste vide afin de préserver le comportement
actuel après mise à jour. Les valeurs inconnues sont conservées lors de la
persistance, mais ignorées par l’interface tant qu’aucun fournisseur
correspondant n’est installé. Cela prépare les futurs identifiants
`custom:<id>`.

Aucun secret ni paramètre Moonlight ne doit être copié dans `config.toml`.

## Modèle agnostique

### Nœuds du catalogue

Le Home doit consommer une arborescence et non des types propres aux sources :

```dart
sealed interface class CatalogNode {
  String get id;
  String get title;
  String? get subtitle;
  String? get badge;
  Uri? get artwork;
}

abstract interface class CatalogApplication implements CatalogNode {
  ApplicationLaunchSpec get launchSpec;
}

abstract interface class CatalogFolder implements CatalogNode {
  List<CatalogNode> get children;
}
```

IDs réservés :

```text
local:<application-id>
moonlight:<host-id>:<application-id>
folder:local
folder:moonlight:<host-id>
custom:<folder-id>
```

`CatalogFolder` ne contient aucune logique de lancement. Le contrôleur ne doit
recevoir qu’un `CatalogApplication`.

### Présentation des sources

Une étape dédiée transforme les applications fusionnées en nœuds racine :

```text
catalogues local + Moonlight
           │
           ▼
CatalogOrganizer(folderSources)
           │
           ▼
List<CatalogNode> racine
```

`CatalogOrganizer` est un service Dart pur et déterministe. Il :

1. classe les applications selon le namespace de leur ID ;
2. crée les dossiers demandés ;
3. laisse les autres applications à la racine ;
4. omet les dossiers vides ;
5. conserve l’ordre des sources et des applications.

Ordre racine initial :

1. applications/dossier local ;
2. applications/dossier Moonlight.

## État de navigation

Le focus doit représenter le chemin courant :

```dart
class CatalogNavigationState {
  List<String> get folderPath;
  String? get selectedNodeId;
  Map<String, String> get rememberedSelectionByPath;
}
```

Chemins :

```text
/                         racine
/folder:local             applications locales
/folder:moonlight:gaming  applications Sunshine
```

Intentions nécessaires :

- `movePrevious()` / `moveNext()` ;
- `openSelectedFolder()` ;
- `back()` ;
- `replaceCatalogPreservingFocus()`.

Algorithme de conservation du focus lors d’un rafraîchissement :

1. rechercher l’ancien `selectedNodeId` dans le niveau rafraîchi ;
2. sinon sélectionner le voisin à l’ancien index ;
3. sinon le dernier élément ;
4. si le dossier courant a disparu, remonter jusqu’au premier parent existant ;
5. si la racine est vide, utiliser un état vide sans index invalide.

`B` dans un dossier est consommé par le Home. À la racine, il conserve son
comportement global actuel.

## Interface Home

### Tuile dossier

Une tuile dossier utilise le même système de focus qu’une application, mais
avec une présentation identifiable :

- titre « PC local » ou « Moonlight » ;
- badge optionnel avec le nombre d’applications, rendu dans la quatrième
  cellule de l’aperçu (jamais en pastille par-dessus un artwork, qui masquait
  la vignette et sa légende) ;
- pictogramme dossier/source, avec le compteur sous l’icône quand aucun artwork
  n’est disponible ;
- aperçu composé au maximum de trois artworks enfants plus la cellule de
  comptage ;
- placeholder si aucun artwork n’est disponible.

Les tuiles ne doivent pas tester le namespace `moonlight:`. Le rendu repose
uniquement sur le type `CatalogFolder` ou `CatalogApplication`.

### En-tête

Dans un dossier, le libellé de section affiche le titre du dossier et peut
ajouter un fil d’Ariane minimal :

```text
ACCUEIL  ›  MOONLIGHT
```

Les indications de boutons affichent `B Retour` uniquement à l’intérieur d’un
dossier.

## Settings

Ajouter une catégorie ou une ligne dans les réglages du Home :

```text
Accueil
  Organisation en dossiers    Aucun › PC local › Moonlight › Les deux
```

Action :

```dart
enum SettingsRowAction {
  // ...
  cycleFolderSources,
}
```

Le cycle est déterministe :

```text
Aucun → PC local → Moonlight → Les deux → Aucun
```

À chaque changement :

1. mettre à jour `Settings.folderSources` ;
2. écrire atomiquement `config.toml` ;
3. recalculer uniquement l’organisation du catalogue ;
4. préserver le focus selon les règles précédentes ;
5. afficher un toast de confirmation.

La ligne doit être atteignable avec D-pad, épaules et bouton `A` comme les
autres réglages.

## Découpage d’implémentation

### Étape 1 — Configuration

- ajouter `Set<String> folderSources` à `Settings` ;
- parser et sérialiser `folder_sources` ;
- préserver les valeurs inconnues ;
- ajouter les tests de parsing, valeur absente et round-trip.

### Étape 2 — Modèle et organisation

- introduire `CatalogNode` et `CatalogFolder` ;
- faire implémenter `CatalogNode` par `CatalogApplication` ;
- créer `CatalogOrganizer` pur ;
- générer `folder:local` et `folder:moonlight:<host-id>` ;
- tester les quatre combinaisons et les catalogues vides.

### Étape 3 — Navigation

- remplacer le simple index de section par un chemin de catalogue ;
- mémoriser le focus par niveau ;
- câbler `A` pour ouvrir et `B` pour remonter ;
- préserver le focus après réorganisation/rafraîchissement ;
- tester suppression d’application et disparition de dossier.

### Étape 4 — Présentation

- adapter `TileRow` à `CatalogNode` ;
- ajouter une tuile dossier sans logique liée aux sources ;
- ajouter le titre/fil d’Ariane ;
- conserver le rendu actuel des applications.

### Étape 5 — Settings

- ajouter la ligne et l’action `cycleFolderSources` ;
- persister le choix ;
- recalculer le catalogue sans reconstruire les services Moonlight ;
- compléter les tests de navigation manette.

### Étape 6 — Tests et goldens

- ajouter un catalogue avec `local:local-app` et
  `moonlight:gaming-pc:42` ;
- produire un golden pour chacune des quatre organisations ;
- produire les vues ouvertes de « PC local » et « Moonlight » ;
- vérifier les artworks, badges, sous-titres et focus ;
- vérifier que les deux applications produisent leur propre
  `ApplicationLaunchSpec` via la même interface.

## Tests requis

### Dart

- parsing des quatre configurations ;
- round-trip TOML ;
- valeurs inconnues préservées ;
- organisation locale seule, Moonlight seul, les deux et aucun ;
- dossier vide omis ;
- IDs stables et sans collision ;
- ordre déterministe ;
- aucune dépendance de `CatalogOrganizer` à Moonlight ou `MenuEntry`.

### Flutter

- `A` ouvre le dossier ;
- `B` retourne à la racine ;
- focus mémorisé par dossier ;
- focus préservé après rafraîchissement Moonlight ;
- bascule du réglage depuis les Settings à la manette ;
- lancement local et distant depuis un dossier ;
- aucune tentative de lancement lorsqu’un dossier est confirmé.

### Goldens

```text
home_folders_none_1920x1080.png
home_folders_local_1920x1080.png
home_folders_moonlight_1920x1080.png
home_folders_both_1920x1080.png
home_folder_local_open_1920x1080.png
home_folder_moonlight_open_1920x1080.png
settings_home_folders_1920x1080.png
```

Les fixtures doivent explicitement contenir :

```text
local:local-app
  title: Local App
  subtitle: Installed locally
  executable: /usr/bin/local-app

moonlight:gaming-pc:42
  title: Remote App
  subtitle: Gaming PC
  host: 192.168.1.20
  profile: realtime
```

## Compatibilité et migration

- aucune migration de fichier n’est nécessaire ;
- l’absence de `folder_sources` conserve l’affichage sans dossiers ;
- les IDs d’applications existants ne changent pas ;
- changer l’organisation n’altère ni les favoris futurs, ni le cache artwork,
  ni les sélections Moonlight ;
- revenir à « Aucun » restaure immédiatement la présentation à plat.

## Hors périmètre initial

- renommage des dossiers système ;
- réorganisation manuelle par glisser-déposer ;
- dossiers imbriqués personnalisés ;
- plusieurs hôtes Moonlight ouverts simultanément ;
- règles automatiques par genre ou plateforme ;
- édition de dossiers avec clavier virtuel.

Ces possibilités restent compatibles avec les IDs `custom:<id>` et le modèle
arborescent proposé.

## Définition de terminé

La fonctionnalité est terminée lorsque :

- les quatre choix sont persistés et utilisables à la manette ;
- le Home affiche exactement les sources demandées sous forme de dossiers ;
- `A` et `B` permettent d’entrer et sortir sans perdre le focus ;
- local et Moonlight restent indiscernables pour les widgets d’application ;
- un rafraîchissement distant ne casse ni le niveau courant ni la sélection ;
- les tests Dart, Flutter, goldens, l’analyse et le build Linux passent.
