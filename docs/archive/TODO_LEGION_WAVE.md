# TODO_LEGION_WAVE — Prochaine vague matériel, alim, perf & confort (Legion Go)

> Feuille de route temporaire pour la prochaine grande vague de développement dédiée à la Legion Go (à supprimer ou archiver après implémentation et tests réels sur la console).

## 1. Relevés matériels exécutés sur la Legion Go *(le 23/12/2026)*

> Relevés faits via SSH sur `thomas@10.0.0.76` (Bazzite, session `ogui-steam-embedder`).

- [x] **Vibration & LEDs RGB (`hid-lenovo-go` / `go:rgb:joystick_rings`)** :
  - **LEDs RGB** : `/sys/class/leds/go:rgb:joystick_rings/` — **tous les attributs en `-rw-rw-rw-` (zéro root !)**
    - `enabled`: `true` (`enabled_index`: `true false`)
    - `brightness`: `19` (`max_brightness`: `100`)
    - `mode`: `custom` (`mode_index`: `dynamic custom`)
    - `effect`: `monocolor` (`effect_index`: `monocolor breathe chroma rainbow`)
    - `multi_intensity`: `7 0 100` (`multi_index`: `red green blue`, max `100 100 100`)
    - `speed`: `50` (`0-100`), `profile`: `2` (`1-3`)
  - **Vibration** : `/sys/devices/pci0000:00/0000:00:08.1/0000:c2:00.3/usb1/1-3/1-3:1.2/0003:17EF:61EB.0015/rumble_intensity` (aussi accessible via `/sys/class/leds/go:rgb:joystick_rings/device/rumble_intensity`)
    - Valeurs : `off low medium high` (actuel : `high`)
    - **Permissions** : `-rw-rw-r-- root:input` — règle udev `deploy/udev/99-switch-launcher-legion-go.rules` installée et vérifiée le 23/12/2026.
    - Attributs `left_handle/` et `right_handle/` également présents (`rumble_mode`, `rumble_notification`, `auto_sleep_time`, `imu_enabled`, tous `root:root`).
- [x] **CPU Boost, SMT & EPP** :
  - `/sys/devices/system/cpu/cpufreq/boost` = `0` (`root:root`, déjà piloté via `steamos-manager` / `PowerStation`).
  - `/sys/devices/system/cpu/smt/control` = `on` (`root:root`, déjà piloté via `PowerStation`).
  - `/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference` = `balance_performance` (`-rw-rw-r-- root:wheel` — règle udev `deploy/udev/99-switch-launcher-legion-go.rules` installée et vérifiée le 23/12/2026).
  - Valeurs disponibles : `default performance balance_performance balance_power power custom dynamic`.
- [x] **Ventilateur, charge & `platform_profile`** :
  - **Aucun `fan*_input` ni `pwm*`** dans `/sys` (`/sys/devices/platform/yogafan` n'expose pas de `hwmon` sur ce noyau) → lecture RPM et mode « Ventilateur max » **indisponibles** actuellement.
  - `/sys/class/power_supply/BATT/charge_types` = `[Standard] Long_Life` (déjà couvert par la limite de charge) ; `charge_behaviour` = `[auto] force-discharge`. **Pas de vitesse de charge lente/normale/rapide** exposée.
  - `/sys/firmware/acpi/platform_profile` = `custom` (`low-power balanced performance`).
  - Manettes attachées : seules `ACAD`, `BATT`, `ucsi-source-psy-USBC000:001/002` dans `/sys/class/power_supply` (pas de batteries L/R séparées attachées ; à re-tester détachées).
- [x] **VRAM / GTT (`amdgpu`)** :
  - `mem_info_vram_total` = **512 Mo** (`536870912`, UMA **Auto** déjà optimal), utilisé 92 Mo.
  - `mem_info_gtt_total` = **7,4 Go** (`7943532544`), utilisé 464 Mo.
- [x] **Sorties audio PipeWire & écrans DRM** :
  - Sink actif : `36. Legion GO [Audio/Sink]` (filter-chain PipeWire avec correction EQ devant `63. Ryzen HD Audio Controller Stéréo analogique`, vol `0.40`). **Attention** pour `AudioRoutePort` : bien conserver la sélection du filter-chain `Legion GO`.
  - Écrans DRM : `card1-eDP-1: connected`, `card1-DP-1..8: disconnected`, `card1-Writeback-1: unknown`.
- [x] **D-Bus actifs** : `com.steampowered.SteamOSManager1`, `org.shadowblip.PowerStation`, `org.shadowblip.InputPlumber`, `org.opengamingcollective.cardwire`.

---

## 2. Lot A — Alimentation, Thermique & Perf CPU/GPU

- [x] **CPU Boost (On / Off à chaud)** — *implémenté, à valider sur la cible* :
  - Ajouté sous *Avancé* dans le menu rapide (`QuickRow.cpuBoost`, `PerfField.cpuBoost`), par jeu et globalement (`GamePerfProfile`), via `steamos-manager` (`CpuBoost1`) et repli `PowerStation` (`CpuControlSource`), avec bulle d'aide (`HelpBubblePanel`).
  - Prioritaire à bas/moyen TDP (8–15 W) et avec **FSR 4 INT8** : évite les pics CPU à 5,1 GHz qui consomment le budget TDP au détriment du GPU RDNA 3.
- [x] **EPP (`amd_pstate_epp`)** — *implémenté, à valider sur la cible* :
  - Contrat `EppPort` (`lib/src/features/quick_menu/application/epp_port.dart`) + `UnsupportedEpp` + `LinuxEpp` écrivant `energy_performance_preference` sur tous les `cpu*/cpufreq/` et validant la valeur contre `energy_performance_available_preferences` (`test/epp_test.dart`).
  - Ligne `QuickRow.epp` sous *Avancé* dans le menu rapide (masquée si indisponible), accès écriture `root:wheel` via `deploy/udev/99-switch-launcher-legion-go.rules` (installée et vérifiée).
  - Couplage automatique avec le mode **Éco Max** (`power`) dans `PerfProfileApplier` (priorité : override manuel > Éco Max > profil jeu/global) et persistance dans `GamePerfProfile` (`PerfField.epp`, `game_config_schema.dart`, `quick_menu_input.dart` ; `test/perf_profile_test.dart`, `test/power_source_profile_test.dart`).
- [x] **SMT (On / Off à chaud)** — *implémenté, à valider sur la cible* :
  - Ajouté sous *Avancé* dans le menu rapide (`QuickRow.smt`, `PerfField.smtEnabled`), par jeu et globalement (`GamePerfProfile`), via `PowerStation` (`CpuControlSource`), avec bulle d'aide. Nombre de cœurs CPU (`QuickRow.cpuCores`) ajouté en bonus (valider `CoresEnabled` quand le SMT est coupé).
- [x] **Profil Secteur vs Batterie automatique** — *implémenté, à valider sur la cible* :
  - `PowerSourceProfileState` (`lib/src/features/battery/models/power_source_profile_state.dart`) + `PowerSourceProfileNotifier` (`lib/src/app/power_source_profile_controller.dart`) + overlay transitoire `applyPowerSourceProfile` / `clearPowerSourceProfile` dans `PerfProfileApplier` (priorité : override manuel > Éco Max > Secteur/Batterie > profil jeu/global).
  - Réglages `ac_battery_profile_enabled`, `ac_tdp_watts` (25 W), `ac_refresh_rate` (144 Hz), `battery_tdp_watts` (15 W), `battery_refresh_rate` (60 Hz) dans *Paramètres › Énergie & écran › Profil secteur / batterie* (`test/power_source_profile_test.dart`).
- [x] **Mise en veille automatique après extinction d'écran** — *implémenté, à valider sur la cible* :
  - En complément de *Extinction de l'écran* à l'accueil, réglage optionnel *Veille automatique* (`auto_sleep_minutes` : désactivé / 15 / 30 min sur batterie uniquement) dans `ScreenBlanker` appelant `PowerPort.execute(PowerAction.sleep)` (`test/screen_blanker_auto_sleep_test.dart`).
- [ ] **Ventilateur (mode silencieux / pleine vitesse)** — *bloqué côté noyau (relevé 23/12/2026)* :
  - Lecture RPM (`fan1_input` dans `LinuxSystemMonitor`) et affichage dans `QuickPerfTab` **déjà implémentés** côté code.
  - **Constat matériel** : aucun `fan*_input` ni `pwm*` exposé sur cette Legion Go (`yogafan` sans nœud `hwmon`). Ne rien implémenter tant qu'un driver EC/hwmon ne l'expose pas.
- [ ] **Vitesse de charge en jeu** — *non exposé côté noyau (relevé 23/12/2026)* :
  - `/sys/class/power_supply/BATT` n'expose que `charge_types` (`[Standard] Long_Life`, déjà géré par la limite de charge) et `charge_behaviour` (`[auto] force-discharge`). Pas de charge lente/normale/rapide disponible.

---

## 3. Lot B — Matériel & Périphériques spécifiques Legion Go

- [x] **LEDs RGB des joysticks (`go_rgb_joystick_rings`)** — *implémenté, à valider sur la cible* :
  - Contrat `LedPort` (`lib/src/features/led/application/led_port.dart`) + `UnsupportedLed` + `LinuxLed` sur `/sys/class/leds/go:rgb:joystick_rings/` + `ledSyncProvider` (`lib/src/providers/led_providers.dart`).
  - Modes : **Éteint** (`off`), **Couleur d'accentuation** (`accent`, synchronisé sur `settings.accent`), **Blanc** (`white`), réglage `led_mode` et ligne *Paramètres › Affichage › LEDs des joysticks* (masquée si non supportée) (`test/led_test.dart`).
  - Feedback d'état ajouté via `resolveLedColor` (`lib/src/providers/led_providers.dart`) : batterie faible (rouge), mode Éco Max (vert éco), charge (vert), tout en respectant `LedMode.off`.
- [x] **Intensité de vibration des manettes (`RumblePort`)** — *implémenté (partie `hid-lenovo-go`), à valider sur la cible* :
  - Contrat `RumblePort` (`lib/src/features/rumble/application/rumble_port.dart`) + `UnsupportedRumble` + `LinuxRumble` sur `/sys/class/leds/go:rgb:joystick_rings/device/rumble_intensity` (`off` / `low` / `medium` / `high`) + `rumbleSyncProvider` (`lib/src/providers/rumble_providers.dart`).
  - Réglage `rumble_intensity` et ligne *Paramètres › Affichage › Vibration* (masquée si indisponible) (`test/rumble_test.dart`), accès écriture `root:input` via `deploy/udev/99-switch-launcher-legion-go.rules` (installée et vérifiée).
  - Support manettes externes Bluetooth/USB ajouté via `LinuxEvdevRumble` (`EV_FF` / `FF_GAIN` `0..0xFFFF`) et `CompositeRumble` (`lib/src/features/rumble/application/linux_evdev_rumble.dart`, `test/rumble_evdev_test.dart`).
- [x] **Cible virtuelle DualSense (`ds5`) en option / par jeu** — *implémenté, à valider sur la cible* :
  - `ControllerProfilePort` (`lib/src/features/controllers/application/controller_profile_port.dart`) + `InputPlumberControllerProfile` (`lib/src/providers/controller_profile_providers.dart`) + `InputPlumberInputService.setTargetGamepad` (`xb360` par défaut, `ds5` au choix).
  - Réglage global `target_gamepad` dans *Paramètres › Manettes › Manette virtuelle*, et persistance/override par jeu via `ControllerProfileStore` (`controller_profiles.json`) appliqué dans `session_follower.dart` (`test/controller_profile_store_test.dart`, `test/controller_profile_test.dart`).
- [x] **Remapping rapide des palettes arrière (`LeftPaddle1/2`, `RightPaddle1/2/3`)** — *socle & store implémentés, à valider sur la cible* :
  - `patchInputPlumberProfile` étendu avec `paddleMappings` (`supportedPaddleButtons`) et `InputPlumberInputService.setPaddleMappings` re-patchant depuis `_baseProfileYaml` sans perte (`packages/launcher_input_inputplumber/test/inputplumber_profile_test.dart`, `inputplumber_input_service_test.dart`).
  - Persistance globale et par jeu dans `ControllerProfileStore` (`controller_profiles.json`), appliquée/restaurée automatiquement dans `session_follower.dart` (`test/controller_profile_store_test.dart`).
  - Lignes *Manette virtuelle* et *Palettes arrière* intégrées dans `GameConfigPage` (globales et par jeu, masquées si `!controllerProfilePort.isSupported`).
- [x] **Batteries individuelles des contrôleurs détachables (L / R)** — *implémenté & protocole validé sur la cible (23/12/2026)* :
  - `unmatchedControllerBatteriesProvider` et `weakestControllerBatteryProvider` prennent désormais en compte toutes les batteries rapportées (plus aucune batterie L/R ignorée sur *Manettes*), et `controllerBatterySide` ajoute un repère `L`/`R` subtil dans `ControllerBatteriesRow` (`test/controller_battery_test.dart`).
  - **Constat matériel (23/12/2026)** : les manettes ne passent pas par Bluetooth (`hci0` bloqué) ni `/sys/class/power_supply/*`, mais par le récepteur interne `hid-lenovo-go` (`17ef:61eb` / `hidraw1` ou `17ef:61ed` / `hidraw2`, interface `input2`, rapport HID passif `0x04` à ~125 Hz : `byte[5/6]` gauche, `byte[7/8]` droite, `0x04` = en charge).
  - Helper C++20 `switch-launcher-legion-battery` (`native/daemon/`, 56 Ko) + `switch-launcher-legion-battery.service` prêts (contournent le `chmod 000` d'InputPlumber via `/run/switch-launcher/legion-go-battery`), lus par `LinuxControllerBattery` (`legion_go_battery_parser.dart`). Alerte batterie faible manette configurable par pas de 5 % (`low_controller_battery_warning_percent`, défaut 25 %).
- [x] **Bouton Capture d'écran (`QuickAccess2`)** — *implémenté, `grim` absent sur Bazzite* :
  - Contrat `ScreenshotPort` + `UnsupportedScreenshot` + `LinuxScreenshot` (`grim` vers `~/Pictures/switch-launcher/`) + `screenshotPortProvider`, câblage `NavKey.screenshot` / `ui_screenshot` dans le shell avec toast traduit (`test/screenshot_port_test.dart`).
  - **Constat matériel (23/12/2026)** : `grim` n'est **pas installé** sur la Legion Go (et `gamescopectl screenshot` n'existe pas sur cette version). Nécessite une stratégie gamescope/pipewire dédiée ou un outil installé.

---

## 4. Lot C — Confort Console, Audio, Mode Docké & RAM

- [x] **Sélecteur de sortie audio dans le Menu Rapide (`wpctl`)** — *implémenté, à valider sur la cible* :
  - Contrat `AudioRoutePort` + `AudioRoute` + `UnsupportedAudioRoute` + `LinuxAudioRoute` (`wpctl status` / `wpctl set-default`) parsant `Sinks:` **et** `Filters:` (`[Audio/Sink]`) pour préserver `Legion GO`.
  - Ligne `QuickRow.audioOutput` dans le Menu Rapide (affichée uniquement quand ≥ 2 sorties sont disponibles) (`test/audio_route_test.dart`).
- [x] **Mode Docké intelligent (écran externe USB-C / TV)** — *implémenté (écran interne + audio HDMI), à valider sur la cible* :
  - `ExternalDisplayPort` / `LinuxExternalDisplay` (scan `/sys/class/drm/card*-*/status` hors `eDP-*` et `Writeback-*`) + `ScreenPowerPort.setInternalOn` (`gamescopectl drm_sleep_internal_screen 0/1`) + `AudioRoutesNotifier.setRoute` + `dockSyncProvider` (`lib/src/providers/dock_providers.dart`).
  - Réglage `smart_dock_enabled` dans *Paramètres › Énergie & écran › Mode dock intelligent* (`test/dock_mode_test.dart`).
  - *Reste* : priorisation manette Bluetooth en P1 (pas de réordonnancement P1 dans InputPlumber actuellement).
- [x] **Décodage borné des jaquettes (`AppArtwork`)** :
  - `ArtworkImage` utilise déjà `ResizeImage.resizeIfNeeded((width * dpr).round(), null, image)` (et `LaunchScreen` utilise `ResizeImage` avec `ResizeImagePolicy.fit`). Tous les appelants (`catalog_tile.dart`, `folder_tile_preview.dart`, `overlay_menu.dart`, `switch_game_dialog.dart`, `status_bar.dart`, `application_cover.dart`, `home_screen.dart`) passent `width`.
  - *Micro-optimisation faite* : dans `folder_tile_preview.dart`, passage de la demi-largeur des vignettes 2×2 (`(width - gap - 2 * home.folderGridPadding(gap)) / 2`, clampée > 0) au lieu de `width`.
- [x] **Audit RAM session dédiée** *(relevé le 23/12/2026, `ogui-steam-embedder`)* :
  - **Total** : 15 151 Mo | **Utilisé** : 2 808 Mo | **Disponible** : 12 342 Mo | **Swap** : 0 / 7 575 Mo *(dernier relevé `free -m`, 20:44)*.
  - Principaux RSS : `switch_launcher_embedder` **179 Mo**, `Xwayland :0` **98 Mo**, `mangoapp` **90 Mo**, `cardwired` **83 Mo**, `Xwayland :1` **73 Mo**, `gamescope` **65 Mo**, `firewalld` **57 Mo**, `wireplumber` **51 Mo**, `steamos-manager` **49 Mo** (+20 Mo root), `inputplumber` **33 Mo**, `pipewire` **32 Mo**.
  - `switch-launcherd` ne tournait pas pendant ce relevé (binaire présent dans `~/.local/bin/switch-launcherd`).
- [x] *(Rappel BIOS Legion Go — vérifié le 23/12/2026)* :
  - `UMA Frame Buffer Size` : **512 Mo** (mode **Auto**) + **7,4 Go GTT** — déjà optimal !
  - Ne pas couper de cœurs CPU dans le BIOS (pilotage à chaud déjà dispo dans le Menu Rapide).
  - Sweet spot TDP batterie : ≤ 20–22 W.

---

## 5. Protocole de validation avant clôture

1. ~~Exécuter les relevés § 1 sur la Legion Go pour confirmer les chemins sysfs/permissions exacts (éviter tout code spéculatif).~~ *(fait le 23/12/2026)*
2. Implémenter les lots A, B et C derrière des contrats `*Port` propres (`dart run tool/check.dart` + tests unitaires + goldens + docs EN/FR).
3. Mesurer sur la console en jeu (ex. Prey / Recompia à 12 W et 15 W avec et sans FSR 4) : FPS/frametimes, conso totale (W), RAM, et valider LEDs RGB, vibration, sortie audio, dock et capture d'écran.
4. Supprimer `TODO_LEGION_WAVE.md` une fois la vague terminée et validée.
