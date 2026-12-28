# Runbook — build, déploiement et tests sur la Legion Go

Toutes les commandes ci-dessous ont été exécutées et validées le 21/12/2026.
Plan fonctionnel : `docs/archive/plan/legion_go.md`. À tenir à jour à chaque nouvelle
découverte (règle de doc d'`AGENTS.md`).

## Machines

| Rôle | Accès | Détails |
|---|---|---|
| Poste de dev | Windows 11 | Flutter dans `~/flutter` (Git Bash). Pas d'identité git globale : passer `-c user.name=… -c user.email=…` à chaque `git commit`. |
| Serveur de build | `ssh thomas@10.0.0.3` | Debian 12 (glibc 2.36), Flutter 3.47.3 dans `~/flutter`. Clone de build : `~/projets/switch_launcher-legion` (l'autre clone `~/projets/switch_launcher` n'est pas à toucher). |
| Cible | `ssh thomas@10.0.0.76` | Legion Go 83E1, Bazzite 45 (image bazzite-deck), écran 2560×1600, gamescope 3.17, InputPlumber 0.86, `KillUserProcesses=true`. Bundle installé dans `~/.local/lib/switch-launcher-embedder`. |

**Console hors du réseau local** (client `peer_legiongo`, `10.8.0.4`, du
conteneur `wireguard` du serveur) : depuis le serveur, passer par le conteneur,
sans route à ajouter (validé le 25/12/2026) :

```bash
ssh -o HostKeyAlias=10.0.0.76 \
  -o ProxyCommand='docker exec -i wireguard nc 10.8.0.4 22' thomas@10.8.0.4
```

## 1. Vérifier sur le poste

```bash
export PATH="$HOME/flutter/bin:$PATH"
dart run tool/check.dart
```

Sous Windows, 9 échecs sont attendus, tous propres à Linux : 5 dans
`game_library_test`, 3 `LinuxControllerBattery` dans `status_bar_test`, et
`linux_input_service_test`. Tout autre échec est une régression.

## 2. Builder sur le serveur

`main` n'est pas poussé : le code passe par un bundle git.

```bash
S=<scratchpad>
git bundle create "$S/launcher-main.bundle" main
scp -q "$S/launcher-main.bundle" thomas@10.0.0.3:/tmp/launcher-main.bundle
ssh thomas@10.0.0.3 'cd ~/projets/switch_launcher-legion \
  && git pull -q --ff-only /tmp/launcher-main.bundle main \
  && export PATH=$HOME/flutter/bin:$PATH \
  && dart run tool/build_embedder.dart --mode=release'
```

Si l'on travaille directement sur le serveur (clone `~/projets/switch_launcher`,
`hostname -I` contient `10.0.0.3`), pas de `scp` ni de `ssh` : faire le
`git pull` du bundle dans `~/projets/switch_launcher-legion` en local, et pour
le déploiement (§3), lancer le `tar` du serveur sans le préfixe
`ssh thomas@10.0.0.3` (vu le 21/12/2026).

Le Flutter du serveur (3.47.3) réécrit `pubspec.lock` au build. Si le `git pull` refuse à cause de ce fichier, lancer d'abord `git checkout -- pubspec.lock` (vu le 21/12/2026).

**Moteur release** : le build le télécharge (Google n'en publie pas : binaire
d'`ardera/flutter-ci`, header de `flutter/flutter`) et vérifie les sommes
SHA-256 de `tool/flutter_engine_pins.json`. Après un changement de version de
Flutter, le build s'arrête tant que la révision n'est pas épinglée :

```bash
dart run tool/fetch_flutter_engine.dart --pin   # puis commiter le fichier de pins
```

Le bundle tourne tel quel sur Bazzite. Pour vérifier les bibliothèques :
`ldd switch_launcher_embedder | grep "not found"`.

## 3. Déployer sur la Legion Go

Il n'y a rien à installer côté système. Depuis un clone qui a un accès SSH à
la console, `./deploy/deploy_legion.sh` construit, déploie, met à jour le
fichier de session, relance la session et affiche le journal (`--help` :
`--skip-build`, `--build-only`, `--no-restart`, `--no-session`, `--host`).

À la main, le bundle passe du serveur à la console par un tube SSH, dans un
dossier temporaire d'où son `install.sh` l'installe (jamais par-dessus la
version en cours) :

```bash
ssh thomas@10.0.0.3 'tar -C ~/projets/switch_launcher-legion/build/embedder/release/bundle -czf - .' \
 | ssh thomas@10.0.0.76 'set -e; d=$(mktemp -d); trap "rm -rf $d" EXIT; tar -C "$d" -xzf -
     bash "$d/install.sh" --session bazzite --id "dev-$(date +%Y%m%d%H%M%S)"'
```

Disposition sur la console : `start-embedder.sh` (superviseur, écrit par
`install.sh` seul), `versions/<id>/` (bundle complet, avec `run-session.sh` et
`bin/switch-launcherd`), liens `current` et `previous`. Une ancienne
installation à plat est migrée par le premier `install.sh` (gardée comme
`previous`, `~/.local/bin/switch-launcherd` retiré) ; relancer la session
ensuite. **Cette migration n'a pas encore été faite sur la console.**

Au premier lancement, la config par défaut est créée dans
`~/.config/switch-launcher/config.toml`.
Elle se modifie à chaud par SSH (édition directe ou `sed -i`) : le launcher la
recharge seul et affiche *Configuration rechargée* (README §Configuration).

## 3 bis. Session de jeu dédiée

Le mode jeu de Bazzite démarre le launcher à la place d'OpenGamepadUI et de
Steam. `install.sh --session bazzite` (§3) pose le fichier de session et
l'entrée *Switch Launcher* du bureau ; ensuite :

```bash
ssh thomas@10.0.0.76 'steamosctl switch-to-game-mode'   # ferme la session en cours (Bureau)
```

Le fichier de session lance `start-embedder.sh` (superviseur), qui lance
`current/run-session.sh` (backend `gamescope`) : mini-OSD `bin/switch-launcherd`
de la même version, puis l'embedder. Un dossier `~/.local/lib/switch-launcher`
(ancien runner GTK) ne sert plus et peut être supprimé à la main.

Pour revenir au mode jeu d'origine : `deploy/install.sh bazzite-remove`. Pour
basculer vers le Bureau : bouton *Bureau* du dock, ou
`steamosctl switch-to-desktop-mode`. Pour revenir au jeu depuis le Bureau :
entrée *Switch Launcher* (menu et icône du bureau) ou *Return to Gaming Mode*.

À la sortie de la session (bascule vers le Bureau), systemd tue tout le
service `gamescope-session-plus@ogui-steam` d'un coup par SIGKILL : le
launcher n'a pas d'arrêt propre, et c'est le mode Bureau qui remet
InputPlumber au mode 0.

Le journal du launcher dans la session dédiée :
`journalctl --user -b | grep -E "switch_launcher|gamescope-session"`.

### Embedder natif EGL

**Notes techniques validées sur la Legion Go le 23/12/2026** :
- **Backend `--backend gamescope` unifié sur X11 EGL (`X11EglBackend`)** :
  l'embedder utilise un **seul** `EGLDisplay` + `EGLContext` X11
  (`EGL_KHR_platform_x11`, visuel ARGB32 `Depth: 32`) pour l'accueil (`view 0`)
  et l'overlay `STEAM_OVERLAY` (`view 1`). Répartir les vues entre X11 pour
  `view 0` et Wayland pour `view 1` échoue en multi-vues car le contexte OpenGL
  unique de Flutter ne peut pas partager ni bliter ses FBO `GlBackingStore`
  entre deux `EGLDisplay` distincts (surface overlay transparente).
- **`_NET_WM_PID` obligatoire** sur la fenêtre X11 de l'embedder pour que
  `GamescopeConnector` retrouve la fenêtre et positionne
  `GAMESCOPECTRL_BASELAYER_APPID`.
- **Mesures relevées** (2560×1600, release) : accueil à 144 Hz à `build p95 0.5–0.8 ms`
  et **`raster p95 1.8 ms`** (contre 25–40 ms sur GTK/X11, zéro `glReadPixels`),
  menus Guide et rapide visibles et fluides en surimpression sur un jeu. À 60 Hz,
  `eglSwapInterval(1)` bloque `eglSwapBuffers` sur la VSync (~16,7 ms), ce qui
  inclut l'attente VSync dans le temps `raster` affiché par `[frames]`.
- **Économie d'énergie & RAM (validé le 23/12/2026)** :
  - Sur l'accueil, `PerfProfileApplier.enterHome()` plafonne de manière
    transitoire la dalle à **60 Hz** (`GAMESCOPE_DYNAMIC_REFRESH=60` +
    `GAMESCOPE_FPS_LIMIT=60`) et le TDP à **8 W**, puis restaure le profil au
    lancement d'un jeu. Conso totale système sur l'accueil : **~7,0 W**
    (contre ~7,8 W à 144 Hz), RAM embedder **~131 Mo RSS** (contre ~161 Mo avant
    le trim GPU `FlutterEngineNotifyLowMemoryWarning` au masquage de l'overlay
    et la libération sécurisée des FBO dans `destroyBackingStore`).
  - `FocusFrame` ne relance plus sa pulsation après repos lors d'une mise à jour
    d'ancêtre (0 FPS au repos).
  - **Mini-OSD SHM natif** (`switch-launcherd`, C++20, `docs/daemon-ipc.md`),
    livré dans le bundle : `run-session.sh` le démarre avec
    `--compositor none --socket $XDG_RUNTIME_DIR/switch-launcher/osd-<pid>.sock`
    (~8 Mo RSS, 0 % CPU) et exporte `SWITCH_LAUNCHER_OSD_SOCK`. Les indicateurs
    volume/luminosité (`LevelOsdNotifier`) et les alertes batterie faible en jeu
    (`lowBatteryAlertsProvider`) passent alors par `NativeOsdPort` →
    `switch-launcherd` sans réveiller Flutter, avec repli automatique sur l'OSD
    Flutter si le daemon est absent.
  - Garder `--compositor none` dans le script : un binaire resté à l'ancienne
    version prendrait sinon la main sur le compositeur et la manette.

### Lire les logs du launcher

Deux sources, les mêmes lignes (`horodatage NIVEAU [domaine] message`) :

```bash
# Fichier (tourné à 1 Mio, ancien contenu dans launcher.log.1) :
tail -n 200 ~/.local/state/switch-launcher/launcher.log
tail -f ~/.local/state/switch-launcher/launcher.log

# Journal systemd (stderr) :
journalctl --user -b | grep -E "\[(app|lifecycle|process|gamescope|guide|quickmenu|perf|input)\]"
journalctl --user -u sl-test -f          # essai lancé par systemd-run
```

Niveau : `info` par défaut ; pour tout voir (focus, commandes Sway, états
réseau et batterie), `-E SWITCH_LAUNCHER_LOG=debug` dans le `systemd-run` de
l'essai, ou `Environment=SWITCH_LAUNCHER_LOG=debug` dans l'unité. Un lancement
bloqué se lit dans l'ordre : `[process] spawned … pid= pgid=` (pgid = pid, sinon
`setsid` n'a pas fini), `[lifecycle] window found` ou `no window`,
`[gamescope] baselayer -> appid`, puis `[guide]` / `[quickmenu]` avec les durées
appui → affichage.

**Images lentes** (`[frames]`), une ligne par écran, jamais par image :

```
2026-12-22T21:04:11.532 INFO  [frames] home: 412 frames in 12.3 s at 144 Hz (budget 6.9 ms), 7 over | build p95 3.3 ms, worst 14.1 ms | raster p95 5.0 ms, worst 22.8 ms
```

```bash
grep '\[frames\]' ~/.local/state/switch-launcher/launcher.log | tail -40
```

- Écrans : `home`, `launch` (écran de lancement, même une fois le jeu au
  premier plan), `game` (jeu devant, sans écran de lancement ni menu),
  `settings`, `controllers`, `guide menu`, `quick menu`. Les autres fenêtres
  (Alimentation, options…) comptent pour l'écran qu'elles couvrent.
- `over` : images dont le build (fil Dart) ou le raster (fil GPU) dépasse le
  budget, tiré de la fréquence que gamescope applique, sinon de celle que
  l'écran annonce (60 Hz à défaut). Vérifier les `Hz` de la ligne contre
  `DISPLAY=:0 xprop -root GAMESCOPE_DISPLAY_REFRESH_RATE_FEEDBACK`. Les builds
  jusqu'à `15f8634` comptent toujours à 144 Hz.
- `p95` à 0,25 ms près ; `in … s` va de la première à la dernière image
  comptée, repos compris.
- En `info`, seules les tranches avec au moins une image hors budget sont
  écrites ; en `debug`, toutes.
- Une ligne sort quand l'écran change ou après 30 s d'activité, **à l'image
  suivante** : rien n'est écrit au repos, et son horodatage peut être bien après
  les images (menu Guide ouvert après une heure de jeu). La tranche en cours est
  perdue si le launcher est tué.
- Seul un build *release* donne des temps exploitables.

**FPS d'un jeu** : le launcher ne les mesure pas. Recompia les écrit toutes les
10 s dans son propre journal (parties précédentes dans `pkp.log.prev*`) :

```bash
grep -E 'hitch: [0-9]+ frames in|session summary' ~/Games/Pokopia/Recompia-*/pkp.log
```

## 4. Lancer un essai

**Toujours via `systemd-run --user`** : lancé depuis la session SSH, le
launcher meurt à la déconnexion (`KillUserProcesses=true` envoie SIGTERM et
SIGHUP). `%h` n'est pas développé dans la commande : utiliser `$HOME`.

Avant chaque essai, s'assurer que la console n'est pas utilisée et noter son
état (§5).

**Mode Bureau (KDE), gamescope imbriqué : à privilégier.** Steam ne s'y
superpose pas.

```bash
systemd-run --user --unit=sl-test --collect -E WAYLAND_DISPLAY=wayland-1 \
  -p WorkingDirectory=$HOME/.local/lib/switch-launcher-embedder/current \
  /usr/bin/gamescope -f -W 2560 -H 1600 -w 2560 -h 1600 -- \
  $HOME/.local/lib/switch-launcher-embedder/current/switch_launcher_embedder
```

gamescope transmet `GAMESCOPE_WAYLAND_DISPLAY` au launcher, qui passe donc en
mode gamescope, et son Xwayland est `:2`.

**Dans la session Steam (mode jeu)** : le launcher prend le focus, mais
l'interface Big Picture est une fenêtre `STEAM_OVERLAY` dessinée par-dessus. On
ne voit donc rien. Cette session ne sert qu'à contrôler les propriétés X11 :

```bash
systemd-run --user --unit=sl-test --collect -E DISPLAY=:0 -E GAMESCOPE_WAYLAND_DISPLAY=gamescope-0 \
  -p WorkingDirectory=$HOME/.local/lib/switch-launcher-embedder/current \
  $HOME/.local/lib/switch-launcher-embedder/current/switch_launcher_embedder
```

Les journaux s'affichent avec `journalctl --user -u sl-test`. Le nom de
processus est tronqué à 15 caractères par le noyau : `pgrep -x switch_launcher`
trouve bien `switch_launcher_embedder`.

## 5. Contrôler et restaurer l'état

```bash
IP='org.shadowblip.InputPlumber /org/shadowblip/InputPlumber/CompositeDevice0 org.shadowblip.Input.CompositeDevice InterceptMode'
busctl --system get-property $IP        # 0 en mode Bureau, 1 en session Steam, 2 = manette capturée par le launcher
DISPLAY=:0 xprop -root GAMESCOPECTRL_BASELAYER_APPID GAMESCOPE_FOCUSED_APP GAMESCOPE_FOCUSED_WINDOW
                                       # session Steam au repos : BASELAYER 413091, 769 ; launcher : 2130706432 (0x7F000000)
```

**Arrêter un essai** : `kill -TERM $(pgrep -x switch_launcher)`. **Jamais
`systemctl --user stop sl-test`** pour l'essai imbriqué : l'unité tue gamescope,
et son `gamescopereaper` tue alors le launcher sans arrêt propre, ce qui laisse
la manette en mode 2. Avec SIGTERM, le launcher remet lui-même le mode initial
(vérifié : 2 → 0).

**Restaurer à la main** si le mode est resté à 2, en remettant la valeur
initiale :

```bash
busctl --system set-property $IP u 0    # 1 en session Steam
DISPLAY=:0 xprop -root -f GAMESCOPECTRL_BASELAYER_APPID 32c -set GAMESCOPECTRL_BASELAYER_APPID "413091, 769"
```

**Écran éteint en mode Bureau** : sur batterie, KDE l'assombrit après 60 s,
l'éteint à 120 s et met la console en veille à 5 min (`~/.config/powerdevilrc`).
Pour le rallumer :

```bash
WAYLAND_DISPLAY=wayland-1 XDG_RUNTIME_DIR=/run/user/1000 kscreen-doctor --dpms on
cat /sys/class/drm/card*-eDP-1/dpms     # On / Off
```

Pour un essai sans mise en veille, les clés `DimDisplayWhenIdle=false`,
`TurnOffDisplayWhenIdle=false` et `AutoSuspendAction=0` de `powerdevilrc`
coupent ces délais ; garder une copie (`powerdevilrc.bak`) et la remettre
après l'essai (vu le 21/12/2026).

**Extinction de l'écran en session de jeu** : le launcher l'éteint avec les
ConVar de gamescope, seulement si `XDG_CURRENT_DESKTOP` vaut `gamescope`. Pour
vérifier l'environnement, puis rallumer à la main un écran resté noir :

```bash
tr '\0' '\n' < /proc/$(pgrep -x switch_launcher)/environ | grep -E 'XDG_CURRENT_DESKTOP|GAMESCOPE_WAYLAND'
gamescopectl drm_sleep_internal_screen 0
gamescopectl drm_sleep_external_screen 0
```

Depuis SSH, `gamescopectl` a besoin de `XDG_RUNTIME_DIR=/run/user/1000` et
`GAMESCOPE_WAYLAND_DISPLAY=gamescope-0`.

Ces ConVar restent dans le processus gamescope : un launcher tué laisse
l'écran éteint jusqu'à la fin de gamescope. `start-embedder.sh` remet donc les
deux écrans à `0` dès que l'embedder se termine, quelle qu'en soit la cause (au
plus 1 s ; *a screen could not be switched back on* dans le journal en cas
d'échec), et le launcher les écrit tous à son démarrage. Si le script est tué
avec lui (fin de session), gamescope s'arrête aussi et les ConVar avec lui.

**Bouton power en session de jeu** : `/etc/systemd/logind.conf.d/deck.conf`
(image Bazzite) contient `HandlePowerKey=ignore`, car Steam gère le bouton.
Dans la session du launcher, c'est le launcher qui le lit (`Power Button`,
`/dev/input/event0`, lisible par le groupe `input`) et met en veille. Bouton
ACPI (`PNP0C0C`) : appui et relâchement arrivent ensemble, aucun appui long
possible ; tenu ~4 s, le firmware coupe la machine. Le journal montre `systemd-logind: Power key
pressed short.` même quand rien ne suit ; côté launcher, chercher
`power button:` dans `launcher.log`.

**Limite de charge** : le noyau n'expose que deux modes, `Standard` et
`Long_Life`, sans pourcentage réglable (vu le 22/12/2026). Le mode actif est
entre crochets ; `ChargeThresholdEnabled` d'UPower peut dire `false` alors que
`Long_Life` est actif. L'écriture passe par la session de l'utilisateur, d'où
`systemd-run --user` :

```bash
cat /sys/class/power_supply/BATT/charge_types
systemd-run --user --wait --pipe --quiet busctl call org.freedesktop.UPower /org/freedesktop/UPower/devices/battery_BATT org.freedesktop.UPower.Device EnableChargeThreshold b false   # true : limite remise
```

Pour voir l'inhibition tenue par le launcher :

```bash
busctl --user call org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement/PolicyAgent org.kde.Solid.PowerManagement.PolicyAgent ListInhibitions
```

**Piège : jeux Steam sur le second Xwayland.** gamescope lancé avec
`--xwayland-count 2` (sockets `/tmp/.X11-unix/X0` et `X1`) et
`STEAM_MULTIPLE_XWAYLANDS=1` : Steam (sur `:0`) ouvre les jeux sur `:1`, alors
que `GAMESCOPECTRL_BASELAYER_APPID` reste sur la racine de `:0`. Le launcher
ouvre donc aussi `:1` (`GamescopeConnector`). Si « Démarrage… » ne finit
jamais, chercher la fenêtre du jeu :

```bash
DISPLAY=:1 xwininfo -root -children
DISPLAY=:1 xprop -id <fenêtre> _NET_WM_PID STEAM_GAME
```

**Piège : jeux Proton (`umu-run`).** pressure-vessel lance `Prey.exe` dans
sa propre session (`setsid`) : le launcher suit l'arbre de processus depuis
`umu-run`, pas le groupe. Wine ouvre d'abord une fenêtre de démarrage puis la
remplace : la nouvelle fenêtre doit recevoir le même `STEAM_GAME`, sinon
gamescope reste sur le launcher (`GAMESCOPE_FOCUSED_APP` = `2130706432`). Pour
débloquer à la main :
`DISPLAY=:0 xprop -id <fenêtre> -f STEAM_GAME 32c -set STEAM_GAME <BASELAYER>`.

**Piège : AppImage avec frontend (Recompia).** L'AppImage ouvre d'abord sa
propre fenêtre (`recompia`), puis lance le vrai jeu (`pkp`) dans le même
groupe de process. Seule la première fenêtre recevait `STEAM_GAME` : gamescope
continuait d'afficher le frontend vide pendant que le jeu tournait sans focus
(`unfocused` dans `pkp.log`). Le launcher rattache désormais toute nouvelle
fenêtre du groupe à l'application (`CompositorPort.adoptApplicationWindow`) :
elle reçoit le même appid et gamescope affiche la plus récente. Si la fenêtre
du jeu se ferme, le frontend redevient la fenêtre de l'application. Même
déblocage manuel que ci-dessus.

Une appli Flatpak annonce le PID vu dans son bac à sable (souvent `2`), pas
celui de l'hôte : le launcher le retrouve par la ligne `NSpid:` de
`/proc/<pid>/status` (`ProcessPort.windowPids`). Pour le vérifier :
`grep NSpid /proc/$(pgrep -f /app/)/status`.

### Cgroup d'un jeu

Chaque jeu lancé tourne dans son scope systemd ; le journal du launcher dit
`runs in switch_launcher-game-….scope`, ou `no cgroup for …, signals only`.

```bash
systemctl --user list-units 'switch_launcher-game*' 'app-flatpak-*'
U=<unité>
C=/sys/fs/cgroup$(systemctl --user show "$U" -p ControlGroup --value)
cat "$C/cgroup.events"        # frozen 1 = en pause
echo 0 > "$C/cgroup.freeze"   # dégeler à la main ; kill -CONT ne suffit plus
```

## 5 bis. Services coupés sur la console

Coupés le 22/12/2026 à la demande de Thomas, inutiles sans Steam ni KDE :
`gamemode-news-hook` (actualités du mode jeu de Steam) et
`kunifiedpush-distributor` (notifications poussées de KDE). Ils sont masqués
pour l'utilisateur seulement, sans `sudo` :

```bash
systemctl --user mask --now gamemode-news-hook.service kunifiedpush-distributor.service
systemctl --user reset-failed gamemode-news-hook   # son arrêt le laisse « failed »

# Revenir en arrière (les relance à la prochaine session) :
systemctl --user unmask gamemode-news-hook.service kunifiedpush-distributor.service
```

`ModemManager` (modems 4G/5G, la console n'en a pas) est désactivé au niveau du
système ; pour le remettre : `sudo systemctl enable --now ModemManager`. `sudo`
demande le mot de passe : c'est à Thomas de lancer ces commandes.

Coupés le 25/12/2026, à la demande de Thomas :

- à l'ouverture de KDE, par un fichier `Hidden=true` du même nom dans
  `~/.config/autostart/` (le supprimer pour revenir en arrière) : Steam
  (`steam.desktop`, son Steam Input prenait la manette à VacuumTube), IBus
  (`ibus.desktop`) et KDE Connect (`org.kde.kdeconnect.daemon.desktop`) ;
- *Bazzite Portal* : `~/.config/autostart/bazzite-portal.desktop` supprimé, son
  interrupteur *Launch at startup* le recrée ;
- l'indexation des fichiers : `balooctl6 disable` (`balooctl6 enable`).

**Ne jamais couper `cardwired`**, même avec un seul GPU : la session de jeu lance
son client par `cardwire launch`, qui échoue sans lui. Gamescope s'arrête alors
aussitôt et, après 5 échecs, Bazzite revient sous KDE (vu le 26/12/2026, journal :
`Cannot communicate with cardwired`). Pour réparer :
`sudo systemctl enable --now cardwired`.

InputPlumber journalise en `debug` d'origine (7 400 lignes en 32 min). Pour
passer à `warn`, au prochain démarrage de la console :

```bash
sudo mkdir -p /etc/systemd/system/inputplumber.service.d
printf '[Service]\nEnvironment=LOG_LEVEL=warn\n' | sudo tee /etc/systemd/system/inputplumber.service.d/10-log.conf
```

Supprimer ce fichier pour retrouver les traces, utiles pour un problème de
manette ou de filtre d'événements.

Après un redémarrage d'InputPlumber, le launcher reprend la manette tout seul
en quelques secondes (journal : `InputPlumber controller lost`, puis
`… restored`). S'il ne la reprend pas, relancer la session
(`steamosctl switch-to-game-mode`).

## 5 ter. Réglages CPU / énergie en direct (sans `sudo`)

`steamos-manager` (bus utilisateur) et `powerstation` (bus système) exposent
les réglages CPU sans `sudo` (validé le 23/12/2026) :

```bash
# Couper / réactiver le CPU Turbo Boost (/sys/devices/system/cpu/cpufreq/boost)
busctl --user set-property com.steampowered.SteamOSManager1 /com/steampowered/SteamOSManager1 com.steampowered.SteamOSManager1.CpuBoost1 CpuBoostState u 0   # 1 pour réactiver
cat /sys/devices/system/cpu/cpufreq/boost

# Vérifier les autres états (gouverneur, GPU, gestion d'énergie Wi-Fi, SMT)
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor
cat /sys/class/drm/card1/device/power_dpm_force_performance_level
busctl --user get-property com.steampowered.SteamOSManager1 /com/steampowered/SteamOSManager1 com.steampowered.SteamOSManager1.WifiPowerManagement1 WifiPowerManagementState
busctl --system get-property org.shadowblip.PowerStation /org/shadowblip/Performance/CPU org.shadowblip.CPU BoostEnabled SmtEnabled CoresEnabled
```

**Piège `sched_ext` (`scx_lavd`)** : passer `CpuScheduler` à `"lavd"` via
`SteamOSManager1` démarre `scx_loader.service`, mais sans
`/etc/scx_loader/config.toml`, `scx_loader` reste sur `"unknown"` et
`/sys/kernel/sched_ext/state` reste `disabled`. Un appel direct à
`org.scx.Loader.StartScheduler` en tant qu'utilisateur renvoie `Not allowed!`.

**Batterie des manettes détachables (`hid-lenovo-go`)** : Bluetooth est coupé
sur la console ; les manettes communiquent via le récepteur USB interne
(`17ef:61eb` / `hidraw1` en XInput, `17ef:61ed` / `hidraw2` selon le mode).
Le noyau `7.3.9` n'expose pas encore d'attribut de batterie en sysfs, mais
l'interface USB 2 (`input2`) émet en passif un rapport HID `0x04` (64 octets,
~125 Hz) : `byte[5]` = % gauche, `byte[6]` = statut gauche (`0x01` sur batterie,
`0x04` en charge / branchée), `byte[7]` = % droite, `byte[8]` = statut droite,
`byte[12]`/`byte[13]` = lien (`0x03` sans fil, `0x02` sur rail). Validé le
23/12/2026. Comme InputPlumber masque `/dev/hidraw*` en mode `000` (`root:root`),
le helper C++20 opt-in `switch-launcher-legion-battery` (compilé dans
`native/daemon` avec `switch-launcherd`, pas de dépendance) + service systemd
`switch-launcher-legion-battery.service` (`./deploy/install.sh bazzite-battery`,
nécessite `sudo`) lit `input2` toutes les 5 s et écrit
`/run/switch-launcher/legion-go-battery` (`0644`), consommé par
`LinuxControllerBattery`.

**Ventilateur (`lenovo_wmi_other`)** : sur la Legion Go `83E1` (BIOS `N3CN40WW`,
noyau `7.3.9`), le module `lenovo_wmi_other` est chargé avec `capdata00` et
`capdata01`, mais la table WMI `capdata_fan` (`B642801B-…`) est absente : par
défaut le pilote masque donc les canaux ventilateur (`fan reporting/tuning is
unsupported on this device` dans `journalctl -k`). Le paramètre
`expose_all_fans=1` expose `/sys/class/hwmon/hwmon*/fan1_input` en lecture
seule (`3369–3385 RPM` en direct, validé le 28/12/2026 ; `fan2_input` = `0`, un
seul ventilateur), consommé directement par `LinuxSystemMonitor`. Le paramètre
`relax_fan_constraint=1` expose bien `fan1_target` en écriture (`5500` relu
sans erreur), mais le firmware `83E1` ignore la consigne (`fan1_input` reste
inchangé après 8 s, validé le 28/12/2026) : **seul `expose_all_fans=1` est
utile**. Le pilotage réel (courbe 10 points / FullSpeed) sur `83E1` passe par
le GUID WMI `92549549-4BDE-4F06-AC04-CE8BF898DBAA` (`LENOVO_FAN_METHOD`),
présent sur la console mais sans pilote noyau attaché sur le 7.3.9.

```bash
# Essai à chaud (lecture RPM seule) :
sudo modprobe -r lenovo_wmi_other
sudo modprobe lenovo_wmi_other expose_all_fans=1

# Persistant au démarrage (lecture RPM seule) :
echo 'options lenovo_wmi_other expose_all_fans=1' \
  | sudo tee /etc/modprobe.d/lenovo-fan.conf
```

Notes complémentaires relevées le 28/12/2026 : lockdown noyau à `[none]`
(`/dev/port`, `/dev/mem` et `/sys/firmware/acpi/tables/DSDT` accessibles en
`root`, `iasl` installé) ; `CONFIG_ACPI_EC_DEBUGFS`, `ec_sys` et `acpi_call`
absents ; `yogafan` chargé mais ne liste pas la `83E1` ; `steamos-manager`
n'a pas de section ventilateur dans sa config `legion_go`.

## 5 quater. Wi-Fi perdu en pleine partie (changement de borne)

Constaté trois fois le 25/12/2026 (19 h 00, 20 h 27 et 21 h 06) sur une Freebox
qui diffuse le même nom sur plusieurs bornes, dont deux en 5 GHz (5260 et
5640 MHz) et une en 6 GHz (6375 MHz). `wpa_supplicant` quitte la borne pour une
autre, l'authentification échoue, puis toutes les bornes expirent, celle
d'origine comprise. Un stream (Nightjar) s'arrête environ 10 s
plus tard.

Le changement suit la recherche périodique que NetworkManager demande dès qu'un
réseau a plusieurs bornes connues (`bgscan` `simple:30:-65:300`, toutes les
5 min) : 5 min 07 après la connexion à 20 h 27 et à 21 h 06, 30 min 40 à 19 h 00.
**La bande seule ne suffit pas** : à 21 h 06 le profil était déjà en 5 GHz, et la
console est passée d'une borne 5 GHz à l'autre.

Le défaut est connu du pilote `mt7921e` avec la puce MT7922, ticket encore ouvert
le 25/12/2026 : <https://github.com/openwrt/mt76/issues/1167> (même enchaînement ;
couper la radio ou relancer NetworkManager n'y change rien, recharger le pilote
ranime la puce). Les saccades toutes les 5 min en streaming ont la même origine :
<https://github.com/ublue-os/bazzite/issues/1735>.

```bash
journalctl -k -b | grep -E 'wlp1s0: (disconnect from AP|associated|auth.*timed out|aborting)'   # -b -1 : avant le redémarrage
journalctl -b -u wpa_supplicant | grep 'Trying to authenticate'   # freq=
journalctl -b -u NetworkManager | grep bgscan                     # absent si la borne est fixée
```

Après la panne de 19 h 00, ni la mise en veille ni trois coupures de la radio
n'ont ranimé la puce ; seul un redémarrage l'a fait.

Une fois connectée en 6 GHz, la console ne liste plus que cette bande (vu le
25/12/2026) : la page du réseau propose donc les bandes de la carte, pas celles
qui sont vues.

**Éviter la panne** : *Paramètres › Connexions › Réseaux Wi-Fi*, **A** sur le
réseau en service, *Bande*, *5 GHz*, puis *Rester sur cette borne*. Sans le
launcher, dans un terminal de la console :

```bash
nmcli connection modify '<réseau>' 802-11-wireless.bssid <adresse>    # '' pour revenir en arrière
nmcli connection up '<réseau>'
nmcli -f IN-USE,BSSID,FREQ,SIGNAL dev wifi list --rescan no           # adresse de la borne en service
```

**En sortir sans redémarrer** : le service de relance recharge le pilote. À
installer une fois (`sudo`, à Thomas de le lancer) :

```bash
./deploy/install.sh bazzite-wifi          # depuis un clone, après build
bash ~/.local/lib/switch-launcher-embedder/current/install.sh --integration-only --wifi-recovery
systemctl start switch-launcher-wifi-reset      # coupe le Wi-Fi quelques secondes
journalctl -u switch-launcher-wifi-reset
grep '\[network\] Wi-Fi' ~/.local/state/switch-launcher/launcher.log
```

**Validé le 25/12/2026** : le choix de la bande (profil modifié, mot de passe
gardé, réseau rejoint en 12 s) et la détection de la coupure (28 s après le
premier échec) ; *Rester sur cette borne* : `bgscan` n'est plus demandé, et aucun
changement de borne en 18 min de stream (essai arrêté à la main). Le même soir,
sans l'option, la console en avait changé 5 à 31 min après chaque connexion.
**Pas encore validé** : un stream de plus de 30 min avec l'option, et la relance,
son service n'étant pas installé ce jour-là. Un essai de relance coupe SSH et le
VPN : rester devant la console. Désinstaller :

```bash
sudo rm /etc/systemd/system/switch-launcher-wifi-reset.service \
  /usr/local/libexec/switch-launcher-wifi-reset \
  /etc/polkit-1/rules.d/50-switch-launcher-wifi.rules
sudo systemctl daemon-reload
```

## 5 quinquies. Piloter le launcher à distance

Envoyer un bouton (`busctl`, sans `sudo`), appui puis relâchement :

```bash
for v in true false; do
  busctl --system call org.shadowblip.InputPlumber \
    /org/shadowblip/InputPlumber/CompositeDevice0 \
    org.shadowblip.Input.CompositeDevice SendEvent sv DBus:ui_down b $v
done
```

- `DBus:ui_*` (`ui_guide`, `ui_quick`, `ui_accept`, `ui_back`, `ui_up`…,
  `ui_l1`, `ui_r1`) : seul le launcher les reçoit. **À utiliser dès qu'un jeu
  est ouvert.** `Gamepad:Button:South` et les autres partent au jeu.
- **Capturer l'écran avant chaque validation** : le dock retient sa dernière
  position, et une touche de trop y ouvre *Bureau* ou *Alimentation*. Retour :
  `steamosctl switch-to-game-mode`.
- Capture avec les menus du launcher (seulement quand l'un d'eux est affiché),
  écrite dans `/tmp/gamescope.png` :
  ```bash
  DISPLAY=:0 xprop -root -f GAMESCOPECTRL_REQUEST_SCREENSHOT 32c \
    -set GAMESCOPECTRL_REQUEST_SCREENSHOT 2
  ```
  Sinon, l'image du jeu ou de l'accueil seule :
  `XDG_RUNTIME_DIR=/run/user/1000 GAMESCOPE_WAYLAND_DISPLAY=gamescope-0 gamescopectl screenshot /tmp/x.png`
- Taille de l'écran des jeux Steam : `DISPLAY=:1 xrandr | grep '\*'` ; qui
  l'écrit : `DISPLAY=:0 xprop -root -spy GAMESCOPE_XWAYLAND_MODE_CONTROL`. Le
  client Steam y remet `1, 2560, 1600, 1` ~0,3 s avant le processus du jeu.
- `perf_profiles.json` et `config.toml` : le launcher garde les profils en
  mémoire. Remplacer les fichiers, puis redémarrer la session aussitôt.

Règle udev (rétroéclairage, `sudo` requis), fichier copié depuis
`deploy/udev/` :

```bash
sudo cp 99-switch-launcher-legion-go.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=hid --subsystem-match=cpu --subsystem-match=drm
```

Écriture de `panel_power_savings` refusée (« Périphérique ou ressource
occupé ») alors que les droits sont bons : KWin a pris le réglage pendant un
passage par le Bureau (propriété DRM `adaptive backlight modulation` à `off` au
lieu de `sysfs`), et il le garde après le retour en mode jeu. Redémarrer la
console.

---

## 6. À ne pas faire

- Ne pas créer l'override de session
  `~/.config/gamescope-session-plus/sessions.d/ogui-steam` sans l'accord
  explicite de Thomas (vague D du plan).
- Ne rien installer sur la console sans demander.
- Ne jamais pousser sans qu'on le demande.

## Rebond d'un bouton (un clic en vaut plusieurs)

Relever ce qu'InputPlumber envoie, avec appuis (`1`) et relâchements (`0`) :

```bash
timeout 60 gdbus monitor --system --dest org.shadowblip.InputPlumber \
  | grep --line-buffered InputEvent | while read -r l; do echo "$(date +%T.%3N) $l"; done
```

Le 22/12/2026, 3 clics sur 28 du bouton Legion droit rebondissaient : appui
suivant 7 à 12 ms après le relâchement, contre 76 ms au moins pour un doigt
rapide. Le launcher écarte tout appui à moins de 30 ms du relâchement du même
bouton (`BounceFilter`, `packages/launcher_input_inputplumber`).

---

## 9. Rollback post-mise à jour & secours session (`start-embedder.sh`)

Une mise à jour (`Paramètres › Système › Mise à jour`) installe la version à
côté dans `versions/<version>`, écrit
`~/.local/state/switch-launcher/update_pending`, puis pointe `previous` sur la
version en cours et `current` sur la nouvelle. 15 s après la première image,
`confirmBootHealthy()` supprime `update_pending` et `boot_failures`, écrit
`boot_ok` et rafraîchit les fichiers de session déjà présents.

- **Retour automatique** tant que `update_pending` existe et sans `boot_ok`
  frais : après 2 sorties en erreur (quelle que soit leur durée), ou tout de
  suite si rien n'est confirmé en 60 s (`SWITCH_LAUNCHER_WATCHDOG_SECONDS`, la
  session est tuée). `current` revient à `previous`, la version écartée est
  notée dans `update_rolled_back`. Jamais si `previous` manque ou est
  incomplet. Un arrêt propre (0, 130, 143) n'est pas un échec.
- **Bureau KDE** (gamescope seulement) : 3 échecs de démarrage sans retour
  possible.
- **Vérification manuelle** :
  ```bash
  ls -l ~/.local/lib/switch-launcher-embedder ~/.local/lib/switch-launcher-embedder/versions
  ls ~/.local/state/switch-launcher/{update_pending,update_rolled_back,boot_ok,boot_failures} 2>/dev/null
  journalctl --user -b | grep start-embedder
  ```
