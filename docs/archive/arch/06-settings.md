# Architecture — 06. Paramètres (organisation & lisibilité)

Périmètre : `lib/src/features/settings/models/settings_schema.dart` (`432` lignes),
`lib/src/features/settings/presentation/settings_page.dart` (`758` lignes),
`lib/src/features/settings/application/settings_providers.dart` (`204` lignes),
`packages/launcher_ui/lib/src/theme/settings_style.dart` (`217` lignes),
`lib/src/i18n/strings.dart`.

> **Validation (machine avec Flutter/Dart)** : `dart run tool/check.dart`.
> Tout style, couleur, espacement et décoration **doit** passer par
> `context.style` (`packages/launcher_ui/lib/src/theme/settings_style.dart`) ; vérifié par
> `test/theme_debt_test.dart`.
>
> **Note goldens** : les PNG `test/goldens/settings_*.png` actuels affichent
> encore `Moonlight` dans la sidebar (vestige d'avant son retrait). Après
> validation visuelle volontaire, régénérer avec :
> `flutter test --update-goldens test/screenshot_test.dart`.

## Ordre d'exécution recommandé

Plusieurs tâches touchent `settings_schema.dart` et `settings_page.dart` :
1. **`S1` d'abord** (re-découpage des catégories, impacte les tests et traductions).
2. **`S2`** (enrichissement de `RowDef` + décision sur `closeSteamAfterGame`).
3. **Parallèle possible après `S2`** :
   - Agent A : `S3 + S4 + S5` (`settings_page.dart` + `settings_style.dart` + clés `strings.dart`).
   - Agent B : `S6` (`settings_providers.dart` — saut des lignes inactives dans `SettingsNavNotifier`).

> **Attention chevauchement** : ne pas lancer `S1` / `S2` / `S5` en parallèle de
> `docs/archive/arch/04-i18n-errors.md` (`C1`) sur `lib/src/i18n/strings.dart`.

---

### [x] S1 — Réorganiser `kSettingsSchema` en 7 catégories équilibrées
- **Fichiers** : `lib/src/features/settings/models/settings_schema.dart` (lignes 195–426), `lib/src/i18n/strings.dart`, tests qui référencent des index de catégorie (`rg 'kSettingsSchema|categoryIndex' test/`).
- **Problème** : déséquilibre fort entre `Appearance` (**19 entrées** mêlant langue, thème, audio, accueil, barre d'état et dock), `Applications` (**1 ligne**), `Controllers` (**2**), `Profile` (**3**) et `Games` (**11**).
- **Action** :
  - Passer à **7 catégories cohérentes** (tiennent sans scroll dans la sidebar en 720p et 1080p) :
    1. **Profil** (3) : `Name`, `Picture`, `Choose a picture…`
    2. **Bibliothèque** (~11, fusion `Games` + `Applications`, 3 sections) :
       - *Sources* : `Steam games`, `Close Steam after the game`, `Flatpak applications`, `Desktop entries`, `Emulation`, `Refresh applications`
       - *Dossiers locaux* : `Game folders`, `Detected games`, `Scan folders again`, `Windows games (.exe)`
       - *Mes ajouts* : `Added applications`
    3. **Affichage** (4) : `Language`, `Accent colour`, `Interface size`, `Tile shape`
    4. **Accueil** (9, 3 sections) :
       - *Grille* : `Folder organisation`, `Tile order`, `Tiles per row`
       - *Barre d'état* : `Clock`, `Date`, `Network`, `Battery`, `Controller battery`
       - *Dock* : `Desktop button`
    5. **Audio** (2) : `Sound effects`, `Volume`
    6. **Manettes** (2) : `Guide button`, `Connected controllers`
    7. **À propos** (8, `browsable: true`) : `Version`, `Machine`, `Operating system`, `Kernel`, `Uptime`, `Disk`, `Display`, `IP address`
  - Ajouter les clés FR/EN manquantes (`Library`, `Display`, `Audio`, `Sources`, `Local folders`, `My additions`, `Grid`…).
  - Adapter les tests / scénarios de capture qui ciblaient d'anciens `categoryIndex` ou `rowIndex`.
- **Réalisé** : ordre Profil, Bibliothèque, Affichage, Accueil, Audio, Manettes, À propos (index 0–6). La ligne `FSR 4 in Windows games` (absente de la liste ci-dessus) est restée avec *Dossiers locaux*. Tests et captures adaptés à ces index ; les goldens `settings_*.png` sont à régénérer après revue visuelle (non fait ici).
- **Depuis (22/12/2026)** : FSR 4 a quitté *Bibliothèque* pour une catégorie *Graphismes* (index 3, après *Applications*), dont les lignes viennent du catalogue `kEnhancements`.
- **Vérification** : chaque catégorie tient sans excès de scroll ; aucune catégorie à 1 seule ligne ; parité FR/EN complète ; tests de navigation Paramètres verts.

### [x] S2 — Enrichir `RowDef` (types explicites, aide courte, dépendances)
- **Fichier** : `lib/src/features/settings/models/settings_schema.dart` (lignes 15–56, 198–208, 352–356).
- **Problèmes** :
  1. `RowDef` ne distingue pas clairement une ligne qui **ouvre** un sous-écran/panneau (`Choose a picture…`, `Connected controllers`, `Game folders`, `Added applications`) d'une **action immédiate** (`Scan folders again`, `Refresh applications`) ou d'un **cycle**.
  2. `RowDef('Picture')` (ligne 199) n'a pas `cycles: true` alors qu'il cycle les avatars/couleurs.
  3. Aucun champ pour une courte aide contextuelle (`Folder organisation`, `Tile order`, `Windows games (.exe)` = `Disabled`).
  4. Aucun mécanisme `enabledWhen` pour lier `Volume` à `soundEffects` et `Close Steam after the game` à `steamSource`.
  5. `Close Steam after the game` existe dans l'UI mais n'est pas encore câblé dans le cycle de vie (`TODO.md` ligne 13).
- **Action** :
  - Ajouter les métadonnées minimales sur `RowDef` (ex. `kind` ou drapeaux clairs `navigates` / `isCommand`, `description` optionnelle, `enabledWhen`).
  - Mettre `cycles: true` sur `Picture`.
  - Documenter/remplir `description` sur les quelques réglages ambigus (pas sur chaque ligne évidente).
  - Décider explicitement pour `Close Steam after the game` : le masquer tant que non implémenté, ou l'annoter clairement en attendant le chantier `TODO.md:13`.
- **Réalisé** : `RowDef` gagne `navigates`, `isCommand`, `description` (clé `AppStrings`) et `enabledWhen` (+ `isEnabled(Settings)`) ; `Picture` a `cycles: true` ; `Volume` dépend de `soundEffects`, `Close Steam after the game` de `steamSource`. Cette dernière ligne est appliquée par `SteamGameLauncher` (l'annotation *Pas encore appliqué* a été retirée). `enabledWhen` n'est pas encore honoré par la navigation (`S6`) ni dessiné (`S3`).
- **Vérification** : modèle pur sans dépendance Flutter widget/Riverpod ; `dart run tool/check.dart` vert.

### [x] S3 — Différencier visuellement les types de lignes et aérer les sections
- **Fichiers** : `lib/src/features/settings/presentation/settings_page.dart` (lignes 321–348, 398–527, 625–667), `packages/launcher_ui/lib/src/theme/settings_style.dart` (lignes 126–136).
- **Problèmes** :
  1. Navigation, action immédiate, cycle et lecture seule ont un habillage trop proche (pas de chevron `›` de navigation pour les sous-pages).
  2. Les steppers (`Interface size`, `Tiles per row`) ne montrent aucun repère indiquant qu'ils se règlent avec `←/→` tant qu'on n'est pas entré en édition.
  3. `_SectionHeading` n'a que `rowBottomMargin * 2` (`16 * unit`) au-dessus contre `8 * unit` dessous (`settings_style.dart:126–131`), et la ligne précédente trace toujours son filet `rowRule`.
- **Action** :
  - Ajouter un chevron droit accentué/atténué sur les lignes `navigates`.
  - Afficher des chevrons discrets au repos sur les steppers (sans bouger la valeur à l'entrée en édition).
  - Afficher les lignes désactivées (`enabledWhen == false`) en style atténué (rôle de couleur depuis `context.style`).
  - Afficher `description` sobrement (sous le libellé ou dans une ligne discrète dédiée à la ligne sélectionnée, pour éviter d'alourdir toutes les lignes à la fois).
  - Augmenter l'espace supérieur de `sectionHeadingPadding` (ex. `~28–32 * unit`) et omettre `rowRule` sur la ligne juste avant un `_SectionHeading` ou en fin de liste.
- **Réalisé** : chevron `›` sur les lignes `navigates`, chevrons discrets au repos sur les steppers, lignes `enabledWhen` atténuées (`disabledRowOpacity`), `description` sous le libellé de la ligne sélectionnée, espace au-dessus des titres de section 30 × unit, filet omis avant un titre de section et en fin de liste. Goldens non régénérés (screenshot_test ne compile pas pour l'instant : `ThemeData` material_ui, hors périmètre).
- **Vérification** : `test/theme_debt_test.dart` vert (aucun style codé en dur) ; revue visuelle des nouveaux goldens `settings_*.png`.

### [x] S4 — Corriger le scroll du panneau de contenu + indicateur de défilement
- **Fichier** : `lib/src/features/settings/presentation/settings_page.dart` (lignes 275–328).
- **Problème** : `_rowOffset()` calcule `widget.nav.rowIndex * context.style.settings.rowScrollExtent` (`90 * unit`). Dès qu'il y a des `_SectionHeading` ou un `_CategoryHeading` de hauteur différente, l'offset dérive et coupe le titre de catégorie en haut (visible sur `settings_appearance_1920x1080.png`). De plus, aucun repère visuel n'indique qu'il reste du contenu hors écran.
- **Action** :
  - Attacher une `GlobalKey` par ligne (ou par index de `cat.rows`) et utiliser `Scrollable.ensureVisible` avec un léger contexte (`alignmentPolicy` / `alignment`) — en gardant la première ligne avec le `_CategoryHeading` visible quand on est en haut.
  - Ajouter un indicateur de défilement discret (barre fine ou chevrons haut/bas dans `settings_style.dart`) affiché uniquement quand `maxScrollExtent > 0`.
  - Vérifier la compatibilité avec le défilement tactile (noté dans `TODO.md` ligne 228).
- **Réalisé** : `ListView.builder` + `rowScrollExtent` remplacés par `SingleChildScrollView` + `GlobalKey` par ligne et `Scrollable.ensureVisible` ; la première ligne sélectionnable remonte en haut (titre de catégorie visible) ; `Scrollbar` fin, visible seulement si le contenu dépasse. Non vérifié au tactile sur la cible.
- **Vérification** : naviguer du haut en bas d'`Accueil` et `Bibliothèque` sans couper le focus ni le titre de catégorie en haut.

### [x] S5 — Adapter dynamiquement le libellé `A` du pied de page
- **Fichiers** : `lib/src/features/settings/presentation/settings_page.dart` (lignes 714–757), `lib/src/i18n/strings.dart`.
- **Problème** : `_SettingsHintBar` affiche toujours `Change` / `Modifier` dès que `nav.onContent` est vrai (ligne 746), y compris sur une ligne en **lecture seule** (`About`, `Name`, `Detected games`), une ligne de **navigation** (`Connected controllers`, `Game folders`) ou une **commande** (`Scan folders again`).
- **Action** :
  - Dériver le libellé depuis la ligne courante :
    - `navigates` → `Open` / `Ouvrir`
    - `isCommand` → `Run` / `Lancer`
    - `stepper` (hors édition) → `Adjust` / `Régler`
    - `toggle` / `cycles` → `Change` / `Modifier`
    - lecture seule (`!row.isSelectable`) → masquer le rappel `A` (garder `B`).
- **Réalisé** : libellé de `A` dérivé de la ligne (`Open`, `Run` — clé ajoutée —, `Adjust`, `Change`) ; masqué sur lecture seule.
- **Vérification** : vérifier le pied de page sur `About` (pas de `A`), sur `Connected controllers` (`Ouvrir`), sur `Interface size` (`Régler`), sur `Tile order` (`Modifier`).

### [x] S6 — Respecter `enabledWhen` dans `SettingsNavNotifier`
- **Fichiers** : `lib/src/features/settings/application/settings_providers.dart` (lignes 62–154), `lib/src/features/settings/models/settings_schema.dart`.
- **Dépend de** : `S2`.
- **Problème** : si une ligne devient inactive (`Volume` quand `Sound effects` est off, `Close Steam after the game` quand `Steam games` est off), la navigation manette/tactile ne doit pas permettre de l'actionner (ni la garder sélectionnée de façon incohérente).
- **Action** :
  - Passer `Settings` à un helper `selectableRowIndexesFor(Settings s)` (ou garder `selectableRowIndexes` en défaut et ajouter un helper filtré) utilisé par `SettingsNavNotifier` et `settings_page.dart` (`Touchable`).
  - L'utilisateur voit la ligne grisée mais le focus manette la saute proprement (ou la désactive en `A` selon le choix retenu — préférer sauter la ligne pour une UX console fluide).
- **Réalisé** : `CatDef.selectableRowIndexesFor(Settings)` utilisé par `SettingsNavNotifier` et la page (tactile) ; test dans `test/settings_navigation_test.dart`.
- **Vérification** : test unitaire où `soundEffects` passe à `false` : `down()`/`up()` sautent `Volume`, et le tactile ignore un appui dessus.

---

## À ne pas toucher ici
- La persistance TOML (`config_model.dart`, `config_providers.dart`) et les clés de configuration existantes.
- L'architecture `SettingsContainer` / `SettingsPage` / `SettingsActions` (les actions métier restent dans `SettingsActions`).
- Le navigateur de fichiers (`FilePanel*`, renommé en C6).
- Les nouvelles pages produit (`Affichage/Overscan`, `Réseau/SSID`, clavier virtuel) qui restent suivies dans `TODO_QOL.md`.
