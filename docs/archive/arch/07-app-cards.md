# Architecture — 07. Cartes d'applications, titres & composants réutilisables

Périmètre :
- `lib/src/features/home/presentation/widgets/catalog_tile.dart` (`359` lignes)
- `lib/src/features/home/presentation/widgets/tile_row.dart` (`229` lignes)
- `lib/src/features/home/presentation/widgets/tile_grid.dart` (`270` lignes)
- `lib/src/features/overlay/presentation/overlay_menu.dart` (`276` lignes)
- `lib/src/features/home/presentation/widgets/launch_notice.dart` (`85` lignes)
- `packages/launcher_ui/lib/src/theme/home_style.dart` (`190` lignes)
- `packages/launcher_ui/lib/src/theme/launcher_text.dart` (`183` lignes)

> **Validation (machine avec Flutter/Dart)** : `dart run tool/check.dart`.
> Tout style, couleur, espacement, rayon et texte **doit** venir de
> `context.style` (`test/theme_debt_test.dart`).
>
> **Note goldens** : les PNG `test/goldens/home_*.png` actuels montrent le
> décentrage du titre et contiennent encore `Moonlight`. Après revue visuelle
> volontaire, régénérer avec :
> `flutter test --update-goldens test/screenshot_test.dart`.

## Ordre d'exécution recommandé

1. **`U1` en premier** (tokens dans `HomeStyle` + nettoyage `LauncherText`).
2. **Parallèle possible après `U1`** :
   - Agent A : **`U2`** (`TileTitleBand` + `tile_row.dart` + `tile_grid.dart`).
   - Agent B : **`U3 + U4`** (`AppArtwork` dans `shared/widgets/` + `AppPlaceholderCover` dans `packages/launcher_ui`).
3. **Ensuite** : **`U5`** (`tile_overlays.dart` + `folder_tile_preview.dart` + allègement de `catalog_tile.dart`, brancher `U3` et `U4` dans `CatalogTile` et `OverlayMenu`).
4. **Optionnel** : **`U6`** (`AppIdentityHeader` partagé entre `OverlayMenu` et `LaunchNotice`).

> **Dépendance croisée** : `U5` profite de `C3` (`docs/archive/arch/05-catalog-settings-hygiene.md`,
> déplacement de `AllSoftwareFolder` hors de `catalog_order.dart`) pour
> supprimer l'import vers la couche `application/`.

---

### [x] U1 — Centraliser les tokens de tuiles dans `HomeStyle` et nettoyer `LauncherText`
- **Fichiers** : `packages/launcher_ui/lib/src/theme/home_style.dart`, `packages/launcher_ui/lib/src/theme/launcher_text.dart` (lignes 149–160).
- **Problèmes** :
  1. De nombreux ratios et espacements de tuiles vivent en dur dans `catalog_tile.dart` (`height * .045`, `.07`, `.11`, `.36`, `.44`, `gap * 1.6`, `size * .5`, `.25`, `.35`, `.22`…).
  2. La génération du dégradé placeholder (`HSVColor.fromAHSV(...)`) est inline dans `catalog_tile.dart:240–243`.
  3. `LauncherText.badge` (ligne 150) et `LauncherText.status` (ligne 157) construisent encore des `TextStyle(` directs au lieu d'utiliser `role(...)`.
- **Action** :
  - Ajouter dans `HomeStyle` les helpers/tokens nécessaires : marges internes de tuile (`tileInset`), padding de grille dossier, offsets/paddings des pastilles (`badge`, `sessionIndicator`, `favoriteStar`), taille d'icône dossier, et `placeholderCoverFor(String title)` (dégradé déterministe dérivé du titre).
  - Convertir `LauncherText.badge` et `LauncherText.status` sur `role(...)`.
- **Vérification** : `test/theme_debt_test.dart` vert ; aucun changement visuel involontaire sur les autres écrans.

### [x] U2 — Corriger le centrage et le débordement du titre via `TileTitleBand`
- **Fichiers** : nouveau `lib/src/features/home/presentation/widgets/tile_title_band.dart`, `lib/src/features/home/presentation/widgets/tile_row.dart` (lignes 92–128), `lib/src/features/home/presentation/widgets/tile_grid.dart` (lignes 92–125), `lib/src/features/home/presentation/widgets/catalog_tile.dart` (lignes 19–49).
- **Problèmes** (visibles sur `home_retained_local_1920x1080.png`, `home_all_software_1920x1080.png`, `home_folders_before_click_1920x1080.png`, `home_folder_local_after_click_1920x1080.png`) :
  1. `titleWidth = min(width - 2 * safeInset, tileSize * 2.6)` est trop large : `.clamp(safeInset, width - safeInset - titleWidth)` pousse la boîte contre le bord, et `TextAlign.center` décale le texte **tout à droite de la 1re tuile** (`Kodi`, `PC local`, `RetroArch`) ou **au-dessus de la tuile voisine à droite** (`Tous les logiciels 14 applications` au-dessus de `Dolphin`).
  2. La formule est dupliquée entre `tile_row.dart` et `tile_grid.dart`.
  3. Dans `tile_row.dart:117`, le titre est dans le `Stack` qui subit `Transform.translate` pendant le scroll au lieu d'être dans un bandeau fixe comme dans `tile_grid.dart`.
- **Action** :
  - Déplacer `SelectedTitle` dans `tile_title_band.dart` et créer **`TileTitleBand`** (partagé par `TileRow` et `TileGrid`, **hors** du `Transform.translate` de scroll).
  - Utiliser un **`CustomSingleChildLayout`** qui mesure la largeur intrinsèque réelle du texte (bornée à `min(tileWidth * 2.6, screenWidth - 2 * safeInset)`), la centre sur `anchorX = tileLeft + tileWidth / 2`, puis ne la décale que du strict minimum pour rester dans `[safeInset, screenWidth - safeInset]`.
  - Conserver `maxLines: 1`, `overflow: TextOverflow.ellipsis` et `AnimatedOpacity`.
- **Vérification** :
  - Test widget vérifiant sur `1280×720` et `1920×1080` que :
    - pour la 1re tuile, un titre court (`Kodi`) est centré sur le centre X de la tuile 0 ;
    - pour la dernière tuile, un titre court ou moyen ne déborde pas au-delà de `screenWidth - safeInset` et reste aligné sur sa tuile ;
    - un titre très long est tronqué avec ellipse sans déborder ni lever d'erreur de layout.
  - Revue visuelle des 4 goldens cités plus haut.

### [x] U3 — Extraire `AppArtwork` (chargement d'image unique et réutilisable)
- **Fichiers** : nouveau `lib/src/shared/widgets/app_artwork.dart`, puis branchement dans `CatalogTile`, `FolderTilePreview` (`catalog_tile.dart:92–101, 172–192, 231–237`) et `OverlayMenu` (`overlay_menu.dart:169–213`).
- **Problème** : la résolution `Uri` → `resolveAssetPath` → `Image.file` avec `cacheWidth: (width * dpr).round()` et `errorBuilder` est dupliquée 3 fois.
- **Action** :
  - Créer `AppArtwork` (paramètres : `Uri? artwork`, `double width`, `double? height`, `BorderRadius? borderRadius`, `Widget fallback`, `BoxFit fit = BoxFit.cover`).
  - Lire `scope.assetsRoot` et `MediaQuery.devicePixelRatioOf(context)` en interne (zéro `existsSync()`).
  - Réutiliser `AppArtwork` partout où une jaquette d'app est affichée (tuile accueil/grille, vignette 2×2 de dossier, vignette header `OverlayMenu`).
- **Vérification** : tests unitaires/widgets avec URI `null`, `file://`, asset relatif, et fichier introuvable (bascule vers `fallback` sans erreur).

### [x] U4 — Extraire `AppPlaceholderCover` (layout anti-collision & ligne de base stable)
- **Fichiers** : nouveau `packages/launcher_ui/lib/src/widgets/app_placeholder_cover.dart`, `packages/launcher_ui/lib/src/theme/home_style.dart`.
- **Problèmes** (`catalog_tile.dart:239–277`, visibles sur `home_1920x1080.png` et `home_folder_local_after_click_1920x1080.png`) :
  1. Le monogramme est centré dans tout le cadre tandis que le titre est en `Positioned` en bas : risque de proximité/collision sur les tuiles `16:9` ou petites tuiles de grille (`PPSSPP`, `mGBA`).
  2. La hauteur du titre interne change selon que `entry.badge` est nul ou non (`Firefox` plus bas que `RetroArch`/`Kodi`), cassant l'alignement horizontal entre tuiles voisines.
  3. Couleurs `HSVColor` calculées inline au lieu du thème (`U1`).
- **Action** :
  - Utiliser `context.style.home.placeholderCoverFor(title)` (`U1`).
  - Structurer en `Column` / `Padding` proportionné (`Expanded` pour le monogramme centré dans l'espace restant + légende en bas avec padding fixe **ou** réserve droite propre quand un badge est présent), de sorte que le texte ne chevauche jamais ni le monogramme ni le badge et reste sur la **même ligne de base** entre tuiles voisines (avec et sans badge).
  - Prévoir un booléen optionnel `showCaption` (défaut `true`) pour faciliter une évolution future vers des covers épurées.
- **Vérification** : tests de rendu sur ratios `1:1`, `4:3` et `16:9` (petite grille et grande rangée), avec titre court, titre très long et avec/sans badge — zéro overflow (`tester.takeException() == null`).

### [x] U5 — Découper `catalog_tile.dart` en composants atomiques
- **Fichiers** :
  - nouveau `packages/launcher_ui/lib/src/widgets/tile_overlays.dart` (`TileBadge`, `SessionIndicator`, `FavoriteStar` pilotés par `HomeStyle`)
  - nouveau `lib/src/features/home/presentation/widgets/folder_tile_preview.dart` (aperçu 2×2 ou icône pour `CatalogFolder` / `AllSoftwareFolder`)
  - `lib/src/features/home/presentation/widgets/catalog_tile.dart` (allégé en assembleur ~80 lignes)
- **Problème** : `catalog_tile.dart` (`359` lignes) mélange 6 responsabilités et des ratios magiques.
- **Action** :
  - Déplacer `TileBadge`, `SessionIndicator` et `FavoriteStar` dans `tile_overlays.dart` en remplaçant les multiplicateurs bruts par les tokens `HomeStyle` (`U1`).
  - Déplacer `_folderPreview` dans `folder_tile_preview.dart` (en réutilisant `AppArtwork` et `TileBadge`).
  - Garder `CatalogTile` comme simple composition : `ClipRRect` → surface → média (`FolderTilePreview` / `AppArtwork` + `AppPlaceholderCover`) → overlays positionnés.
  - Préserver la `ValueKey('retained-session-indicator')` sur `SessionIndicator` (utilisée par les tests existants).
- **Vérification** : tous les tests `folder_tile_test`, `retained_session_*` et goldens accueil/grille passent sans casser les clés/exports attendus (ré-exporter si nécessaire pour minimiser le churn d'imports).

### [ ] U6 *(optionnel)* — Extraire `AppIdentityHeader` pour les modales
- **Décision (non fait)** : examiné, pas extrait. `OverlayMenu` (titre `dialogTitle`, `titleGap`, vignette dans un `ModalCard` avec `header`) et `LaunchNotice` (titre `listItem`, `noticeGap`, deux lignes muted, `Row` `min`) ne partagent que `Row[leading | Column]` ; un widget paramétré par leading/titre/lignes/gaps/styles serait un simple wrapper sans réduction réelle de duplication.
- **Fichiers** : nouveau `lib/src/shared/widgets/app_identity_header.dart`, `lib/src/features/overlay/presentation/overlay_menu.dart` (lignes 100–129), `lib/src/features/home/presentation/widgets/launch_notice.dart` (lignes 49–78).
- **Problème** : les cartes d'état d'application (`OverlayMenu`, `LaunchNotice`) recomposent chacune à la main `[leading (artwork/spinner) | titre + sous-titre]`.
- **Action** : extraire un petit widget réutilisable `AppIdentityHeader(leading, title, subtitle)` basé sur `style.modal` et `style.text`, puis l'utiliser dans `OverlayMenu` et `LaunchNotice`.
- **Vérification** : goldens `overlay_1920x1080.png` et `home_launching_1920x1080.png` visuellement identiques.

---

## À ne pas toucher ici
- La géométrie responsive globale de `ResponsiveMetrics` (calcul de `tileSize`, `gridColumns`, `visibleTiles`, `safeInset`) — hors scope de ce chantier.
- Le mécanisme tactile `_TileTapRegion` / `_GridTouch` (garder les coordonnées identiques).
- La règle `test/theme_debt_test.dart` (tout nouveau rôle passe par le thème, jamais de contournement).
