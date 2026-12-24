# 10 — Overlay en jeu (menu rapide) : fluidité & profils par jeu

Analyse de la latence / lourdeur du menu rapide en surimpression (`QuickMenu`),
stratégie **réutiliser l'existant vs réimplémenter en Flutter**, et feuille de
route pour se rapprocher du Quick Access Menu de Steam (profil par jeu, limite
FPS, taux de rafraîchissement, scaling/FSR, VRS, HUD de perf).

> **Contrainte `AGENTS.md`** : toute nouvelle capacité système passe par un
> contrat `*Port`, implémentation Linux séparée, sélection unique dans
> `providers/`, et repli `Unsupported*`.
>
> **Validation (sur machine avec Flutter/Dart)** :
> `dart run tool/check.dart`. Les contrôles gamescope / `steamos-manager` /
> `mangoapp` sont **à vérifier sur la Legion Go avant implémentation** (voir
> section dédiée).

---

## 1. Pourquoi ça rame aujourd'hui (constats vérifiés dans le code)

### A. Double rendu `QuickMenu` dans les deux `FlutterView`
- `lib/src/features/home/presentation/home_container.dart` (lignes 58–64) masque
  les modales uniquement quand `overlayVisible` est vrai — il ne vérifie
  **pas** `nativeGuideVisible` pour `QuickMenu`.
- En jeu sous gamescope (seconde `FlView` active via `LauncherViewsRoot` /
  `GuideWindowContent`), `QuickMenu` est donc monté et animé **à la fois**
  dans la vue principale cachée **et** dans la vue overlay visible.

### B. Chaîne d'ouverture séquentielle bloquante
- `lib/src/app/shell/input/quick_menu_input.dart` (lignes 27–42) :
  1. `await ctrl.openQuickMenu()` attend `_acquireInputIsolation()` (D-Bus
     `InputPlumber.setInterceptMode(always)` dans `_modeQueue`) **puis**
     `_guideWindow?.show()`.
  2. À la **1re ouverture**, `guide_window.cc` (lignes 170–179) attend
     `first_frame_received` (après création de la `FlView` et un
     `Future.delayed(Duration.zero)` dans `guide_window.dart:112`).
  3. `DBusSteamOsManager` et `DBusLogindBrightness` (`dbus_quick_settings_sources.dart:15,59`)
     ouvrent leurs clients D-Bus **à la volée** au 1er appui en jeu.
  4. `quickSettingsProvider.notifier.load()` n'est lancé **qu'après**
     `modal.show(...)` : la 1re frame affiche tout à « Indisponible », puis saute.

### C. I/O séquentielle à chaque ouverture et à chaque ajustement
- `lib/src/features/quick_menu/application/linux_quick_settings.dart` (lignes 93–137)
  enchaîne **7 appels en série** (aucun `Future.wait`) :
  1. `Process.run('wpctl', ['get-volume', '@DEFAULT_AUDIO_SINK@'])`
  2. lecture sysfs `/sys/class/backlight/*`
  3. D-Bus `AvailablePerformanceProfiles`
  4. D-Bus `PerformanceProfile`
  5. D-Bus `TdpLimitMin`
  6. D-Bus `TdpLimitMax`
  7. D-Bus `TdpLimit`
- Changer le profil de performance rappelle `await load()` (re-7 appels en série,
  `quick_menu_provider.dart:72`).
- Maintenir `←/→` sur le volume spawne un `wpctl set-volume` **par pression**,
  sans file sérialisée ni coalescing (`quick_menu_input.dart:87–105`) : risque
  de commandes dans le désordre et de saccades.

### D. Coût graphique de la surimpression sur écran 2560×1600
- `linux/runner/guide_window.cc` (lignes 103–145) crée une fenêtre X11
  **plein écran** avec visuel RGBA transparent même quand seul le panneau
  latéral droit (`modal.sidePanelWidth`) est affiché. Gamescope compose donc
  une surface 4MP+ par-dessus le jeu à chaque frame animée.
- `packages/launcher_ui/lib/src/theme/launcher_surfaces.dart` (lignes 45–53) : ombre
  `BoxShadow(blurRadius: 40 * unit)` sur toute la hauteur du panneau.
- `packages/launcher_ui/lib/src/widgets/focus_frame.dart` (lignes 134–141) : `MaskFilter.blur`
  recalculé pendant les 2 `AnimationController` (`_pulse` + `_pop`).
- `lib/src/features/quick_menu/presentation/quick_menu.dart` (ligne 46) :
  `ref.watch(quickSettingsProvider)` reconstruit toute la `Column` à chaque
  cran de volume / luminosité / TDP au lieu d'un `select` par ligne.

---

## 2. Stratégie : réutiliser l'existant vs Flutter

**Approche hybride recommandée (exactement dans l'esprit du dépôt) :**
garder **l'UI Flutter actuelle** (cohérente, tactile + manette, thème graphite,
zéro nouveau runtime UI) et **réutiliser les briques Linux déjà présentes sur
Bazzite** derrière des contrats `*Port` — ne réinventer ni le compositing perf,
ni le monitoring GPU/FPS, ni la gestion matérielle AMD/Ryzen.

| Domaine | Décision | Pourquoi |
|---|---|---|
| **Panneau latéral UI** | **Flutter existant** (optimisé) | Cohérence UX/thème/tactile/manette, déjà maintenu et testé par goldens |
| **Profils par jeu (persistance + auto-apply)** | **Dart pur** | Un simple store JSON/TOML indexé par `app.id`, appliqué au lancement et restauré au retour |
| **TDP, profils perf, horloge GPU, charge batterie** | **Réutiliser `steamos-manager`** (D-Bus) | Déjà intégré (`DBusSteamOsManager`), éviter tout `ryzenadj` codé en dur |
| **FPS limit, refresh rate, FSR / scaling, sharpness, tearing, VRS gamescope** | **Réutiliser `gamescope`** (atomes X11 via `launcher_gamescope`) | Même mécanisme que `GAMESCOPECTRL_BASELAYER_APPID` déjà en place ; effets immédiats à chaud |
| **VRS / Half-rate shading par env (fallback driver)** | **Lancement jeu** (variables env) | Si l'atome gamescope runtime n'est pas disponible sur la build cible, `RADV_FORCE_VRS` ne s'applique qu'au démarrage du jeu |
| **HUD perf en jeu (FPS, frametime, CPU/GPU, temp, W, batterie)** | **Réutiliser `mangoapp` / MangoHud** | Déjà présent sous Bazzite via `GAMESCOPE_EXTERNAL_OVERLAY` (cf. `docs/archive/plan/legion_go.md`) ; coût quasi nul vs HUD Flutter |
| **Volume / luminosité** | **Existant + cache/coalescing** | Pré-chauffer les clients D-Bus au boot, sérialiser + coalescer les écritures `wpctl` (ou basculer plus tard sur libpipewire si besoin) |

---

## 3. Tâches de correction & d'évolution

| ID | Tâche | Risque |
|---|---|---|
| `Q1` [x] | Ne plus monter `QuickMenu` (ni `PowerMenu`/`PowerConfirmDialog`) dans `HomeContainer` quand `nativeGuideVisible` est vrai | Faible |
| `Q2` [x] | Paralléliser `LinuxQuickSettings.read()` (`Future.wait`), garder un **cache en mémoire** (affichage instantané puis rafraîchissement) et **pré-chauffer** `DBusClient` / `first_frame` de la vue overlay (fait : `Future.wait`, lecture lancée en parallèle de l'ouverture de la fenêtre, cache = dernier état du notifier ; **reste** : pré-chauffe `DBusClient`/`first_frame`, à mesurer sur la cible) | Faible |
| `Q3` [x] | Coalescer / sérialiser les écritures rapides (`volume`, `brightness`, `tdp`) — 1 appel en vol max + dernière valeur demandée | Faible |
| `Q4` | Alléger le rendu du panneau en jeu : micro-`select` par ligne dans `QuickMenu`, option « mode léger » sur `FocusFrame`/`sidePanel` (sans blur coûteux en jeu), et évaluer côté `guide_window.cc` une fenêtre dimensionnée/positionnée au seul panneau droit (hors fallback multi-modale) | Moyen |
| `Q5` [x] | Introduire le modèle & store **`GamePerfProfile`** (global + override par `app.id`, champ `enabled`), appliqué dans le cycle de vie (`launching`/`resuming`) et restauré à la fermeture/retour accueil (fait : `models/game_perf_profile.dart`, `perf_profile_store.dart`, `perf_profile_applier.dart`, providers dans `perf_providers.dart`, branché sur le flux d'état du `ShellController` ; `QuickSettingsPort.setGpuClock(int?)` ajouté ; **reste** : le toggle *Global / Ce jeu* de `Q8`, un profil d'économie d'énergie configurable au retour accueil, validation en session de jeu) | Moyen |
| `Q6` [x] | Introduire le contrat **`DisplayPerfPort`** (dans `launcher_gamescope` : limite FPS, refresh rate, mode/filtre de scaling, sharpness, tearing, VRS si supporté par la build gamescope) + extension de `SteamOsManagerSource` (GPU clock min/max si exposé) (fait : contrat dans `features/quick_menu/application/display_perf_port.dart` plutôt que dans le package, car il ne porte aucun type X11 ; `LinuxDisplayPerf` écrit les atomes sur la racine via `X11Session`, VRS par fichier ; `SteamOsManagerSource.gpuClock/setGpuClock/resetGpuClock` ; **reste** : câblage UI et `QuickSettingsPort` en `Q8`, validation en session de jeu) | Moyen |
| `Q7` [x] | Introduire le contrat **`PerfOverlayPort`** pilotant `mangoapp` (niveaux `off` → `detail`), contrôlé depuis une ligne du `QuickMenu` (fait : contrat, `LinuxPerfOverlay` par fichier `$MANGOHUD_CONFIGFILE`, repli ; **reste** : la ligne du menu, en `Q8`) | Faible → Moyen |
| `Q8` [x] | Restructurer `QuickMenu` en 2 onglets légers (ex. *Rapide* : luminosité, volume, son/écran ; *Performance* : portée *Global / Ce jeu*, HUD, FPS/Hz, TDP, profil, GPU, scaling/FSR, VRS) avec les composants `ModalPanel` (`D1`) (fait : onglets *Rapide* / *Performance* en en-tête, **L / R** ; `PerfMenuNotifier` (`perf_menu_provider.dart`) branché sur `DisplayPerfPort`, `PerfOverlayPort` et `perfProfilesProvider` ; lignes portée, HUD, FPS, profil, TDP, GPU, filtre, netteté ; `PerfProfileApplier.begin/markTouched` pour restaurer ce qui est réglé à la main ; **reste** : lignes Hz et VRS, validation en session de jeu, golden à régénérer) | Moyen |

### Détails clés de `Q2` (fluidité perçue immédiate)
- **Pré-chauffer au démarrage** (ou après `home` prête, hors premier frame) :
  - ouvrir les `DBusClient` de `DBusSteamOsManager` et `DBusLogindBrightness` ;
  - éventuellement créer/pré-rendre la `FlView` Guide une fois au repos (à
    mesurer sur cible : vérifier qu'elle reste masquée `STEAM_OVERLAY = 0` et
    ne consomme pas d'idle GPU).
- **À l'ouverture (`toggle`)** :
  - afficher immédiatement le **dernier état connu** (cache) dès que la surface
    est prête ;
  - lancer `read()` en parallèle (`Future.wait([volume, backlight, steamos])`)
    et mettre à jour les lignes individuellement sans bloquer l'affichage.

### Détails clés de `Q4` (surface transparente plein écran)
- `QuickMenu` occupe seulement la bande droite (`sidePanelWidth`), mais
  `guide_window.cc` mappe actuellement une fenêtre `2560×1600` RGBA complète.
- Deux pistes à tester sur la Legion Go :
  1. **Court terme (Dart)** : retirer ou réduire le `blurRadius` du `sidePanel`
     et le `MaskFilter.blur` de `FocusFrame` sur la surface overlay, et passer
     un `select` par ligne dans `QuickMenu`.
  2. **Moyen terme (`guide_window.cc`)** : si gamescope respecte correctement
     la géométrie X11 d'une fenêtre `STEAM_OVERLAY`, comparer le coût GPU entre
     plein écran RGBA et fenêtre ancrée à droite uniquement (attention : le menu
     Guide et les modales centrées ont besoin du plein écran, il faudrait donc
     soit redimensionner avant `show`, soit utiliser deux géométries).

### Détails clés de `Q5` (profil par jeu)
- Modèle immuable (`lib/src/features/quick_menu/models/game_perf_profile.dart`) :
  - Clé : `'global'` ou `app.id` (ex. `steam:12345`, `games:/...`).
  - Champs nullable (= « hériter du global » quand null) : `fpsLimit`,
    `refreshRate`, `scalingMode`, `scalingFilter`, `sharpness`, `allowTearing`,
    `vrs`, `performanceProfile`, `tdpWatts`, `gpuClockMhz`, `perfOverlayLevel`.
- Stockage : `$XDG_STATE_HOME/switch-launcher/perf_profiles.json` (même
  convention que `history.json`, ne pas polluer `config.toml`).
- **Auto-apply** :
  - au passage d'un jeu en `running` / `resuming` : appliquer le profil effectif
    (global + override du jeu) ;
  - au retour à l'accueil (session fermée ou conservée en pause) : restaurer le
    profil global (ou un profil d'économie d'énergie configurable).
  - Un toggle dans le panneau *Performance* bascule entre *Global* et *Profil
    de « <Nom du jeu> »* (avec action « Réinitialiser sur le global »).

---

## 4. À vérifier sur la Legion Go (SSH, lecture seule) avant `Q6`/`Q7`

Ne pas deviner les noms d'atomes gamescope ni les interfaces D-Bus de la build
Bazzite installée. Relever d'abord sur la cible :
1. Atomes exposés par gamescope 3.17 :
   `DISPLAY=:0 xprop -root | grep -i gamescope`
   et vérifier `GAMESCOPE_FPS_LIMIT` / `REFRESH` / `SCALING` / `VRS` /
   `ALLOW_TEARING` / `EXTERNAL_OVERLAY` dans la version exacte de
   `terra-gamescope`.
2. Interfaces & propriétés D-Bus de `steamos-manager` :
   `busctl --user introspect com.steampowered.SteamOSManager1 /com/steampowered/SteamOSManager1`
   (confirmer GPU clock, TDP min/max hors `custom`, charge batterie, fan).
3. Présence et pilotage de `mangoapp` (config file / socket / niveau HUD) et
   cohabitation avec `STEAM_OVERLAY`.
4. Mesure de latence d'ouverture (avant/après `Q1`–`Q4`) entre l'appui Legion R
   et l'affichage visible.

### Relevé du 21/12/2026 (Legion Go, Bazzite, `terra-gamescope-3.17.0^1`, gamescope `3.17.0-ogc1+`)

Relevé en lecture seule. Atomes listés par `strings` sur le binaire, car la console était en mode Bureau. D-Bus lu par `busctl --user introspect`.

**Gamescope (atomes X11)** :
- Présents : `GAMESCOPE_FPS_LIMIT`, `GAMESCOPE_ALLOW_TEARING`, `GAMESCOPE_SCALING_FILTER`, `GAMESCOPE_NEW_SCALING_FILTER`, `GAMESCOPE_NEW_SCALING_SCALER`, `GAMESCOPE_SHARPNESS`, `GAMESCOPE_FSR_SHARPNESS`, `GAMESCOPE_FSR_FEEDBACK`, `GAMESCOPE_EXTERNAL_OVERLAY`, `GAMESCOPE_DYNAMIC_REFRESH`, `GAMESCOPE_DISPLAY_REFRESH_RATE_FEEDBACK`, `GAMESCOPE_VRR_CAPABLE`, `GAMESCOPE_VRR_ENABLED`, `GAMESCOPE_VRR_FEEDBACK`, `GAMESCOPE_LOW_LATENCY`, `GAMESCOPE_COLOR_NIGHT_MODE`, `GAMESCOPE_MANGOAPP_MSG_TYPE`.
- **Pas d'atome `REFRESH` ni `VRS`.** Le taux de rafraîchissement passe par `GAMESCOPE_DYNAMIC_REFRESH`, à confirmer en session de jeu. Le quirk Legion Go déclare `CUSTOM_REFRESH_RATES=60,144`.
- Le VRS ne passe pas par gamescope : la session écrit `1x1` ou `2x2` dans le fichier `$RADV_FORCE_VRS_CONFIG_FILE` (Mesa, mktemp dans `/tmp`, variable exportée à la session, donc héritée par le launcher).
- `$GAMESCOPE_LIMITER_FILE` n'est pas un réglage : gamescope y écrit 1 quand la limite est active, pour les jeux.
- **La limite FPS passe par `gamescopectl debug_set_fps_limit <n>`** (0 = aucune). gamescope 3.17 remet la propriété `GAMESCOPE_FPS_LIMIT` à zéro en interne à chaque image (`_update_app_target_refresh_cycle`, encore vrai en 3.17.2) ; le launcher ne l'écrit plus que pour relire la valeur. La commande choisit aussi la fréquence d'écran : 60 → écran à 60 Hz. Vérifié sur Prey : `GAMESCOPE_LIMITER_FEEDBACK` = 1.
- **Paliers proposés** : gamescope ne garde qu'une image sur N ; à 60/144 Hz, 40 et 45 donneraient 48, 90 et 120 rien. Le menu ne propose que les diviseurs des fréquences lues dans `--custom-refresh-rates` (`/proc/<GAMESCOPE_PID>/cmdline`), et tous les paliers sur un écran externe ou si l'option manque.

**steamos-manager** (bus utilisateur, `com.steampowered.SteamOSManager1`) :
- `PerformanceProfile1` : profils `low-power`, `balanced`, `performance`, `custom`. Défaut suggéré `custom`, actuel `performance`.
- `GpuPerformanceLevel1` : niveaux `auto`, `low`, `high`, `manual`, `profile_peak`. `ManualGpuClock` = 800, bornes `ManualGpuClockMin`/`ManualGpuClockMax` = 800 / 2700 MHz (const). Fréquence GPU min/max : **oui**, en mode `manual`.
- `CpuBoost1`, `CpuScaling1` (gouverneur), `FanControl1` (`FanControlState`), `GpuPowerProfile1` (liste vide sur cette machine).
- **`TdpLimit1` absent de l'introspection** avec le profil `performance`. Le code l'utilise : à vérifier en profil `custom` (écriture, donc pas faite ici).
- **Pas d'interface de limite de charge batterie** : le launcher passe par UPower (`ChargeLimitPort`, *Paramètres › Affichage*).

**mangoapp** :
- `/usr/bin/mangoapp` est relancé en boucle par `gamescope-session-plus`, donc aussi pour la session `ogui-steam`.
- Pilotage par le fichier `$MANGOHUD_CONFIGFILE` (mktemp, initialisé à `no_display`, variable exportée à la session). La session `steam` exporte `STEAM_MANGOAPP_PRESETS_SUPPORTED=1`.
- `PerfOverlayPort` = réécrire ce fichier (`no_display` → presets). mangoapp relit sa config, à confirmer en session.

**Reste à mesurer en session de jeu** (manipulation physique requise) :
- le point 4 (latence d'ouverture) ;
- l'effet réel de `GAMESCOPE_DYNAMIC_REFRESH` (`GAMESCOPE_FPS_LIMIT` : mesuré
  le 22/12/2026, sans effet, voir ci-dessous) ;
- la réécriture à chaud du fichier mangoapp ;
- l'apparition de `TdpLimit1` en profil `custom`.

---

## Dépendances avec les autres chantiers
- Se coordonne avec **`D1`** (`docs/archive/arch/09-dedup-mutualization.md`) pour le
  style partagé `ModalPanel`.
- Se coordonne avec **`R7`** (`docs/archive/arch/08-riverpod-rebuilds.md`) pour les
  micro-`select` et l'évitement des rebuilds inutiles dans `launcher_views.dart`
  et `home_container.dart`.
- **Aucune dépendance** pour `Q1`, `Q2` et `Q3` : livrables immédiatement avec
  le plus fort gain de fluidité ressenti.
