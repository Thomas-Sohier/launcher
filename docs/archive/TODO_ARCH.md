# TODO_ARCH — Index des chantiers d'architecture

Backlog découpé en **un fichier par grande section d'architecture** sous
`docs/archive/arch/`, directement assignable à des sous-agents. Chaque fichier est
autonome (fichiers, lignes vérifiées, problèmes, actions, vérifications et
garde-fous).

> **Validation obligatoire (sur machine avec Flutter/Dart)** :
> ```bash
> export PATH="$HOME/flutter/bin:$PATH"
> dart run tool/check.dart
> ```
> Respecter `strict-casts` et `AGENTS.md` (contrats `*Port`, pas de
> `Platform.is…` hors `providers/`, pas de vrai socket Unix en test sous
> Windows). Mettre à jour `TODO.md` / `README.md` lorsqu'une entrée associée
> est résolue.

## Sections

| Section | Fichier | Tâches | Risque |
|---|---|---|---|
| **01. Cycle de vie & processus** | [`arch/01-lifecycle.md`](arch/01-lifecycle.md) | `A1`, `A2`, `A6`, `B1`–`B5` | Faible → Moyen |
| **02. Compositeurs & bootstrap** | [`arch/02-compositor-boot.md`](arch/02-compositor-boot.md) | `A3`, `A4`, `A5`, `A8` | Faible |
| **03. Shell & routage des entrées** | [`arch/03-shell-input.md`](arch/03-shell-input.md) | `A7`, `C2` | Faible |
| **04. Traductions & gestion des erreurs** | [`arch/04-i18n-errors.md`](arch/04-i18n-errors.md) | `C1` | Faible |
| **05. Hygiène catalogue, accueil & réglages** | [`arch/05-catalog-settings-hygiene.md`](arch/05-catalog-settings-hygiene.md) | `C3`–`C8` | Faible |
| **06. Paramètres (organisation & lisibilité)** | [`arch/06-settings.md`](arch/06-settings.md) | `S1`–`S6` | Faible → Moyen |
| **07. Cartes d'apps, titres & composants** | [`arch/07-app-cards.md`](arch/07-app-cards.md) | `U1`–`U6` | Faible → Moyen |
| **08. Riverpod 3 & rebuilds** | [`arch/08-riverpod-rebuilds.md`](arch/08-riverpod-rebuilds.md) | `R1`–`R7` | Faible → Moyen |
| **09. Déduplication & mutualisation** | [`arch/09-dedup-mutualization.md`](arch/09-dedup-mutualization.md) | `D1`–`D7` | Faible → Moyen |
| **10. Overlay en jeu & profils par jeu** | [`arch/10-ingame-quick-menu.md`](arch/10-ingame-quick-menu.md) | `Q1`–`Q8` | Faible → Moyen |

## Orchestration par vagues (sous-agents)

- **Vague 1 (parallèle)** :
  - Agent 1 : `docs/archive/arch/01-lifecycle.md` — Lot 1 (`A1`, `A2`)
  - Agent 2 : `docs/archive/arch/01-lifecycle.md` — Lot 1 (`A6`)
  - Agent 3 : `docs/archive/arch/02-compositor-boot.md` (`A3`, `A4`, `A5`, `A8`)
  - Agent 4 : `docs/archive/arch/03-shell-input.md` (`A7`, `C2`)
- **Vague 2 (parallèle limité)** :
  - Agent 1 : `docs/archive/arch/01-lifecycle.md` — Lot 2 (`B1 → B2 → B3 → B4`)
  - Agent 2 : `docs/archive/arch/01-lifecycle.md` — Lot 2 (`B5`, côté `ProcessLauncher` / `lifecycle_ports.dart`, branchement final dans `app_controller.dart` après `B4`)
- **Vague 3** :
  - `docs/archive/arch/04-i18n-errors.md` (`C1`, après Vague 2 et sans chevauchement avec `C5` sur `settings_actions.dart` ni avec `S1`/`S2`/`S5` sur `strings.dart`)
  - `docs/archive/arch/05-catalog-settings-hygiene.md` (`C3`–`C8`, parallélisables sauf `C6` à faire seul s'il touche des imports partagés)
  - `docs/archive/arch/06-settings.md` (`S1 → S2`, puis `S3–S5` en parallèle de `S6` ; régénérer les goldens `settings_*.png` côté Flutter après revue visuelle)
  - `docs/archive/arch/07-app-cards.md` (`U1`, puis `U2` en parallèle de `U3 + U4`, puis `U5`, puis `U6` optionnel ; régénérer les goldens `home_*.png` après revue visuelle)
  - `docs/archive/arch/08-riverpod-rebuilds.md` (`R1`, `R2`, `R3`, `R7` parallélisables dès maintenant ; `R4` après `07-app-cards`, `R5` après `06-settings`, `R6` après `R1`)
  - `docs/archive/arch/09-dedup-mutualization.md` (`D1`, `D2`, `D3`, `D5` parallélisables ; `D4` avec `R1`, `D6` après `U3`, `D7` seul après stabilisation de `config_providers.dart`)
  - `docs/archive/arch/10-ingame-quick-menu.md` (`Q1`–`Q3` tout de suite ; `Q4` avec `R7`/`D1` ; `Q5`–`Q8` après vérification SSH des atomes gamescope et interfaces `steamos-manager` sur Legion Go)

## Hors périmètre (à préserver tel quel)

Ne pas confier de refactorisation à des sous-agents sur :
- **Architecture `*Port` + sélection unique dans `providers/*_providers.dart`** (`AGENTS.md`).
- **Découpage monorepo `packages/launcher_*`** (ne pas refusionner `launcher_linux_ffi`).
- **Séparation `*_container.dart` / widgets purs** (selects fins + goldens).
- **Routage des entrées manette hors focus Flutter** (requis par evdev et la seconde `FlutterView` du Guide).
- **Chantiers produit** (`close_steam_after_game`, veille gamescope, clavier virtuel, etc. → restent dans `TODO.md`).
