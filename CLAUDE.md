# CLAUDE.md — switch_launcher

Launcher d'applis Flutter pour Linux/Sway, réplica de l'écran d'accueil Switch,
piloté manette, avec overlay « Guide » qui met l'appli en cours en pause
(`SIGSTOP`). Projet **perso, mono-développeur**. Cible : PC x86-64 Debian 12,
session kiosk Sway.

> Doc produit complète : `README.md`. Spécification : `docs/SPEC.md`.
> Ce fichier ne couvre que **comment lancer, builder et tester**.

## Toolchain

- **Flutter n'est PAS dans le PATH.** Il vit dans `~/flutter`. Préfixer chaque
  session :
  ```bash
  export PATH="$HOME/flutter/bin:$PATH"
  ```
- SDK Dart ≥ 3.6 / Flutter ≥ 3.27 (requis par `Color.withValues()`).
- Le compilateur C (clang/cmake/ninja, via apt) n'est nécessaire que pour le
  **build Linux natif**, pas pour les tests.
- Le dossier `linux/` (runner GTK) est généré, partiellement git-ignoré. S'il
  manque : `flutter create --platforms=linux .` puis réappliquer le patch
  `app_id = fl_launcher` de `docs/linux-runner-patch.md`.

## Commandes courantes

```bash
export PATH="$HOME/flutter/bin:$PATH"

flutter pub get              # dépendances (après clone / changement pubspec)
flutter analyze              # lint (analysis_options.yaml, strict-casts)
flutter test                 # tests de logique pure (pas de matériel/Sway)
flutter build linux --release
```

## Tester visuellement (sans machine cible)

Le projet n'a **pas besoin de Sway ni de manette** pour prévisualiser l'UI. Le
test `test/screenshot_test.dart` rend le vrai arbre de widgets en headless et
compare les PNG de `test/goldens/`. Utiliser `--update-goldens` uniquement
après une revue visuelle volontaire.

```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter test --update-goldens test/screenshot_test.dart
```

Écrans générés dans `test/goldens/` :

| Fichier | Vue |
|---|---|
| `home_1280x720.png` | accueil, petit écran |
| `home_1920x1080.png` | accueil, 1080p |
| `home_3440x1440.png` | accueil, ultrawide |
| `home_dock_1920x1080.png` | accueil, focus sur le dock |
| `overlay_1920x1080.png` | overlay pause (bouton Guide) |
| `settings_*.png`, `controllers_*.png` | Paramètres et Manettes |

Pour écouter les effets sonores (synthétisés, joués via ALSA) :
`dart run tool/play_sounds.dart` ; `--wav build/sounds` les exporte en WAV.

**Workflow de revue visuelle pour Claude** : lancer la commande ci-dessus, puis
`Read` les PNG de `test/goldens/` pour regarder le rendu. C'est la façon de
valider un changement d'UI de mon côté, sans la cible.

> Note : `test/failures/` est produit par un golden strict qui a échoué ; on
> peut l'ignorer / le nettoyer, ce n'est pas une source de vérité.

## Lancer sur la cible (résumé)

Déploiement via `./deploy/install.sh {build|binary|system|user|all}`. Détails,
manette xpadneo, session kiosk et dépannage SSH : voir `README.md` §Build et
§Dépannage.

## Git & workflow

- Dépôt **git local uniquement** (pas de remote pour l'instant).
- **Rester sur `main` en permanence**, sauf indication contraire explicite.
- Mono-dév, usage perso : commits directs sur `main`.
