# Plan — switch_launcher comme launcher principal sur Legion Go (Bazzite + gamescope)

## Constaté sur la console (ssh, 21/12/2026)
- Image `bazzite-deck:stable` 45.20261217, Legion Go 83E1, écran 2560×1600, gamescope 3.17 (terra-gamescope).
- Mode jeu = `gamescope-session-plus ogui-steam` : OpenGamepadUI (Godot) en overlay au-dessus de Steam. Il démontre qu'un client non-Steam fonctionne sous gamescope.
- Pas de HHD : **InputPlumber** 0.86 gère la manette. Legion L = `Gamepad:Button:Guide`, Legion R = `Gamepad:Button:QuickAccess`. En mode intercept, ces boutons sortent en signaux D-Bus (`org.shadowblip.Input.DBusDevice.InputEvent`) au lieu d'aller au jeu.
- TDP, profils de perf et GPU passent par **steamos-manager** (D-Bus `com.steampowered.SteamOSManager1`, adossé à PowerStation). L'interface TDP n'apparaît pas tant que le profil n'est pas `custom` : à vérifier.
- `gamescope-session-plus` lit aussi `~/.config/gamescope-session-plus/sessions.d/<client>`, en dernier. steamos-manager a le nom de session `ogui-steam` codé en dur pour « Retour au mode jeu ».
- Atomes X vérifiés : `GAMESCOPECTRL_BASELAYER_APPID` (focus), `GAMESCOPE_FOCUSED_WINDOW/APP`, `STEAM_GAME` par fenêtre, `STEAM_OVERLAY` (fenêtre d'OGUI), `GAMESCOPE_EXTERNAL_OVERLAY` (mangoapp).
- Runtime présent : gtk3, gtk-layer-shell, ALSA, xprop/xdotool (utiles pour le débogage).

## Étape 1 — Supprimer Moonlight
- Packages `launcher_moonlight*`, providers, source du catalogue, écran Paramètres, état « Stream actif » du FSM et du Guide, tests, goldens, i18n, docs.

## Étape 2 — Contrat `CompositorPort` (refactor sans changement de comportement)
- `AppController` ne construit plus de commandes Sway en texte. Il appelle des intentions : `showLauncher()`, `showApplication(session)`, fenêtre trouvée/apparue pour des PID, `wakeDisplay()`.
- `SwayCompositor` (l'existant) + `UnsupportedCompositor` en repli, sélection unique dans `compositor_providers.dart`. Au passage, injecter `PosixSignals` (corrige les 13 tests Windows).

## Étape 3 — `GamescopeCompositor` (package `launcher_gamescope`, FFI libX11)
- Le launcher pose `STEAM_GAME` sur sa fenêtre. Chaque jeu lancé reçoit son propre appid (`SteamAppId`/`STEAM_GAME`), et le focus bascule en écrivant `GAMESCOPECTRL_BASELAYER_APPID`. La pause par `SIGSTOP` ne change pas.

## Étape 4 — Guide en overlay gamescope
- `GuideWindowPort` gamescope : seconde fenêtre X11 marquée `STEAM_OVERLAY`, à 0 ou 1, comme OGUI. Le repli mono-vue est conservé.

## Étape 5 — Entrées via InputPlumber (pas de grab evdev)
- Nouveau backend `launcher_input_inputplumber` (D-Bus) : `SetInterceptActivation` + signaux `InputEvent`. Legion L ouvre le Guide, Legion R ouvre le **menu rapide**. Les raccourcis actuels A/B/X/Y/croix sont conservés via le gamepad cible.
- Menu rapide = `QuickMenuPort` : implémentation steamos-manager (TDP, profil de perf), luminosité et volume, et un repli. Rien n'est codé en dur pour ryzenadj.

## Étape 5 bis — Batterie dans la barre d'état (prioritaire)
- Aujourd'hui elle est **volontairement absente** (`status_bar.dart:4`, la cible était un PC sur HDMI). La console expose `BATT` + `ACAD` et UPower tourne (vérifié : 76 %, Discharging).
- `BatteryPort` : `UPowerBattery` (D-Bus `DisplayDevice` : pourcentage, en charge / sur secteur, autonomie restante, avec écoute des changements plutôt que du polling) + `UnsupportedBattery` qui masque l'indicateur (PC fixe, Sway, Windows).
- Icône à la façon de la console, à droite de l'heure et du réseau : niveau, éclair en charge, rouge sous 15 %. Réglage `show_battery` (affichée par défaut si une batterie existe). Goldens dédiés : 2560×1600 en charge, faible, et sans batterie.

## Étape 6 — Déploiement Bazzite
- Binaire dans `~/.local/lib/switch-launcher`. Override `~/.config/gamescope-session-plus/sessions.d/ogui-steam` qui remplace `CLIENTCMD` : réversible en supprimant le fichier, et le retour au mode jeu de steamos-manager reste fonctionnel.
- Menu Power : « Bureau » via `steamosctl switch-to-desktop-mode`. Ajouter `deploy/install.sh bazzite`, README, TODO.

## Étape 7 — Catalogue
- Jeux Steam lus hors ligne (`libraryfolders.vdf` + `appmanifest_*.acf`, jaquettes du cache `librarycache`), Flatpaks et `.desktop`.
- **Steam démarré à la demande seulement** : rien au démarrage de la session. Le lancement d'un jeu Steam fait `steam -silent steam://rungameid/<id>`. La session suivie est celle du jeu (appid = `STEAM_GAME`), pas celle du client Steam. Il faut un écran d'attente pendant le démarrage de Steam, et décider si Steam est fermé en quittant le jeu (proposé : oui, réglable).

## Reste à valider sur la cible
- Le focus effectif d'un jeu non-Steam sous `BASELAYER_APPID`, et l'interface TDP de steamos-manager hors profil `custom`.
- Un jeu Steam lancé à froid : délai de démarrage de Steam, et pas de fenêtre Big Picture qui vole le focus (`-silent`).
- La batterie qui se met à jour en direct dans la barre (signal UPower), branchement et débranchement compris.

## Découpage en tâches (orchestration)

Vagues séquentielles ; les tâches d'une même vague sont indépendantes et tournent
en parallèle, chacune sur sa branche (worktree), fusionnées dans `main` entre
deux vagues.

- **Vague A** (parallèle)
  - **A1 — Retrait de Moonlight** (étape 1).
  - **A2 — Batterie** (étape 5 bis).
- **Vague B**
  - **B1 — `CompositorPort`** (étape 2), une fois Moonlight retiré du FSM.
- **Vague C** (parallèle)
  - **C1 — `GamescopeCompositor` + Guide overlay** (étapes 3 et 4).
  - **C2 — Entrées InputPlumber + menu rapide** (étape 5).
  - **C3 — Catalogue Steam / Flatpak / .desktop, Steam à la demande** (étape 7).
- **Vague D**
  - **D1 — Déploiement Bazzite** (étape 6) puis validation sur la console
    (`ssh thomas@10.0.0.76`, lecture seule sauf installation demandée).

Règles communes : `AGENTS.md` (contrats d'abord, doc dans le même changement,
`dart run tool/check.dart` vert), commits sur la branche de la tâche,
pas de push.
