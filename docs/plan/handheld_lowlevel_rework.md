# Plan — Rework bas niveau pour handheld (Embedder natif + Daemon système)

> **Cible** : Legion Go (Bazzite / Gamescope 3.17, 2560×1600, 10–15 W) et Sway kiosk (Debian 12).
> **Principe** : garder **Flutter + Riverpod 3** comme front de présentation unique, tout en sortant de GTK3 (`flutter_linux`) et du process monolithique pour la plomberie bas niveau.
> **Toolchain** : **C++20 + CMake + Ninja** (`clang++`, `cmake`, `ninja`, `wayland-client`, `wayland-egl`, `wayland-protocols`, `egl`, `glesv2`, `x11`, `epoxy`, `cairo` déjà présents sur le serveur de build).

---

## 1. Constat & objectifs mesurables

Mesures actuelles sur Legion Go (voir `BUGS.md` et `docs/guide-window.md`) :
- **Accueil & menus depuis l'accueil (GTK3 / X11)** : raster p95 **25–40 ms** (`glReadPixels` synchrone de 16 Mo/frame dans `fl_compositor_opengl.cc`).
- **Overlay Wayland (`SWITCH_LAUNCHER_WAYLAND_OVERLAY=1`)** : raster p95 **2,8 ms** en jeu, mais cohabitation fragile **GLX (accueil X11) + EGL (overlay Wayland)** sur le même thread (`screen_fit_release_gl_around_paint`).
- **Empreinte en jeu** : processus monolithique Flutter (~200 Mo RSS) portant la FSM `AppController`, les cgroups, l'isolation d'entrée et les toasts/OSD (un avis batterie en jeu réveille une `FlView` complète).

### Objectifs cibles

| Métrique | Aujourd'hui | Cible après Phase 1 | Cible après Phase 2 |
|---|---|---|---|
| Raster p95 Accueil (2560×1600, Gamescope) | 25–40 ms | **< 4 ms** (zéro `glReadPixels`) | < 4 ms |
| Raster p95 Overlay en jeu (10 W) | 2,8 ms (hack GLX/EGL) | **< 3 ms** (EGL pur, sans hack) | < 3 ms |
| Frames soumises sur vue cachée | 0 (filtré Dart) + `SurfaceTrace` | **0 natif** (surface unmapped, sans `SurfaceTrace`) | 0 natif |
| Réveils Flutter pour OSD volume/lum/batterie en jeu | Oui (`FlView` + Dart) | Oui | **0** (OSD SHM natif dans le daemon) |
| Survie d'un jeu pausé si l'UI Flutter plante | Récupération au reboot (`FilePausedSessionStore`) | Idem | **Continuité totale** (daemon indépendant) |
| Empreinte RAM du contrôleur en jeu | ~200 Mo (monolithe) | ~120 Mo (sans GTK + cache purgé) | **< 6 Mo** (daemon seul) + front déchargeable |

---

## 2. Règles non négociables pour les agents Helium

1. **Zéro régression** : le runner GTK3 (`linux/`) et `AppController` Dart restent fonctionnels et compilables jusqu'à validation complète sur la Legion Go. Toute nouvelle brique vit dans `native/` (C++20) ou derrière un `*Port` Dart.
2. **Contrats d'abord (`AGENTS.md`)** : aucun `Platform.is…` ni FFI hors des packages/providers dédiés ; repli propre pour les tests headless et Windows.
3. **Validation obligatoire à chaque tâche** :
   - Côté Dart : `export PATH="$HOME/flutter/bin:$PATH" && dart run tool/check.dart` (0 erreur format/analyze/tests).
   - Côté C++ : `cmake --build build/native && ctest --test-dir build/native --output-on-failure` avec `-Wall -Wextra -Werror`.
4. **Documentation synchronisée** : mettre à jour `docs/monorepo.md`, `docs/guide-window.md`, `docs/ui-architecture.md`, `README.md` / `README.fr.md` et `BUGS.md` dans le même commit que chaque jalon.
5. **Pas de push**, commits atomiques sur la branche/worktree de la tâche.

---

## 3. Architecture cible (vue d'ensemble)

```text
native/
  embedder/                     # Phase 1 : binaire switch_launcher_egl (sans GTK3)
    CMakeLists.txt
    src/
      main.cc                   # boucle epoll + cycle de vie engine
      engine_host.cc/.h         # wrapper libflutter_engine.so + FlutterCompositor multi-vues
      surface_backend.h         # interface abstraite de surface EGL (Wayland / X11)
      wayland_backend.cc/.h     # wl_display, xdg-shell, zwlr-layer-shell-v1, wl_egl_window
      x11_egl_backend.cc/.h     # X11 Window + EGL_KHR_platform_x11 (zéro GLX, zéro glReadPixels)
      input_router.cc/.h        # xkbcommon + wl_pointer/wl_touch/XInput → FlutterPointerEvent/Key
      channels.cc/.h            # codec StandardMethodCodec + switch_launcher/guide_window
    protocols/                  # XML wlr-layer-shell-unstable-v1, xdg-shell (générés via wayland-scanner)
    tests/                      # tests unitaires C++ (codec, state machine surfaces, mock EGL)

  daemon/                       # Phase 2 : binaire switch-launcherd (< 6 Mo RSS, 0 GPU)
    CMakeLists.txt
    src/
      main.cc                   # boucle epoll unique (signaux, socket IPC, pidfd, D-Bus, X11/Sway)
      ipc_server.cc/.h          # Unix socket $XDG_RUNTIME_DIR/switch-launcher/daemon.sock
      protocol.cc/.h            # framing u32 + JSON/CBOR (commandes & snapshots diffés)
      lifecycle_fsm.cc/.h       # FSM AppController portée en C++ (launch, pause, resume, close)
      process_cgroup.cc/.h      # fork/setsid, systemd scope D-Bus, cgroup.freeze/kill, pidfd
      compositor_gamescope.cc   # X11 BASELAYER_APPID, STEAM_GAME, événements X11
      compositor_sway.cc        # IPC Sway natif
      input_global.cc/.h        # InputPlumber D-Bus + evdev fallback (EVIOCGRAB)
      osd_wayland.cc/.h         # Mini-OSD SHM + Cairo sur zwlr-layer-shell-v1 (volume/lum/batterie)
    tests/                      # tests unitaires C++ (FSM, framing IPC, mock compositor/process)
```

---

## 4. Phase 1 — Embedder natif EGL/Wayland sans GTK (`native/embedder/`)

> **Avancement** : Vagues **E1–E3 prêtes** (socle CMake/engine, backends EGL Wayland/X11/hybride, `EngineHost` epoll multi-vues, canal `switch_launcher/guide_window` + entrées, `tool/overlay_bench/run.sh --embedder`, déploiement opt-in `deploy/install.sh bazzite-embedder` et documentation). **Reste à faire** : validation matérielle sur la Legion Go avant bascule par défaut.

**But** : éliminer `glReadPixels` (25–40 ms → < 4 ms sur l'accueil) et supprimer définitivement le conflit GLX/EGL sous Gamescope, tout en gardant exactement la même API Dart (`switch_launcher/guide_window` + `ViewCollection`).

### Vague E1 — Socle CMake, Engine & Backends EGL (parallélisable)

#### Tâche E1.1 — Bootstrap `libflutter_engine.so` + CMake `native/embedder/` *(prêt)*
- **Périmètre** :
  - Script `tool/fetch_flutter_engine.dart` (ou shell) qui lit la révision exacte de l'engine depuis `$HOME/flutter/bin/internal/engine.version` et télécharge/cache `flutter_embedder.h` + `libflutter_engine.so` (debug/profile/release `linux-x64`) dans `build/flutter_engine/<rev>/`.
  - `native/embedder/CMakeLists.txt` compilant `switch_launcher_embedder` en C++20 (`-Wall -Wextra -Werror`), liant `wayland-client`, `wayland-egl`, `egl`, `glesv2`, `x11`, `libflutter_engine.so` (RPATH `$ORIGIN/lib`), et générant les headers `xdg-shell` et `wlr-layer-shell-unstable-v1` via `wayland-scanner`.
  - Intégration dans `tool/build_embedder.dart` : lance `flutter build bundle` (ou `flutter assemble` pour `libapp.so` AOT + `flutter_assets` + `icudtl.dat`), puis assemble le bundle dans `build/embedder/release/bundle/`.
- **Critères d'acceptation** :
  - Un binaire minimal `switch_launcher_embedder` démarre `FlutterEngineRun` en mode headless/test ou fenêtre noire sans erreur de symbole.
  - Le build GTK classique (`flutter build linux`) reste 100 % intact.

#### Tâche E1.2 — Abstraction `SurfaceBackend` + `WaylandBackend` + `X11EglBackend` *(prêt)*
- **Périmètre** :
  - Définir `SurfaceBackend` (`native/embedder/src/surface_backend.h`) :
    - Création de la surface principale (`main`, `view_id = 0`) et de la surface secondaire (`guide`, `view_id = 1`).
    - Opérations : `createEglSurface(viewId)`, `makeCurrent(viewId)`, `present(viewId)`, `setVisible(viewId, bool, bool notice)`, `resize(viewId, w, h, dpr)`, `pollFd()`, `dispatchEvents()`.
  - **`WaylandBackend`** (`wayland_backend.cc`) :
    - Connexion au socket Wayland (`WAYLAND_DISPLAY` sous Sway, ou `GAMESCOPE_WAYLAND_DISPLAY` pour l'overlay sous Gamescope).
    - Surface principale `xdg_toplevel` (`app_id = "fl_launcher"`) sous Sway.
    - Surface Guide `zwlr_layer_shell_v1` (`layer = OVERLAY`, ancrée aux 4 bords, `exclusive_zone = 0`, `keyboard_interactivity = EXCLUSIVE` en mode menu / `NONE` + `wl_region` vide en mode `notice`).
    - Quand `setVisible(guide, false)` : `wl_surface_attach(surface, nullptr, 0, 0)` + `wl_surface_commit` → **le compositeur retire immédiatement la surface, zéro frame résiduelle**.
  - **`X11EglBackend`** (`x11_egl_backend.cc`) :
    - Utilisé **uniquement** pour la fenêtre principale sous Gamescope (où `GAMESCOPECTRL_BASELAYER_APPID` cible les fenêtres X11 portant `STEAM_GAME`).
    - Utilise **`EGL_KHR_platform_x11` (`eglGetPlatformDisplay(EGL_PLATFORM_X11_KHR, xdisplay, ...)`)** — **zéro GLX, zéro GTK, zéro `glReadPixels`** : Flutter rend directement dans l'`EGLSurface` du `Window` X11 plein écran (dimensionné à la géométrie du moniteur XRandR, équivalent de `screen_fit.cc`).
  - **`HybridGamescopeBackend`** (composition légère de `X11EglBackend` pour `view_id = 0` + `WaylandBackend` layer-shell pour `view_id = 1`) :
    - Les deux surfaces utilisent **EGL uniquement** (chacune son `EGLDisplay` + `EGLContext` propre, bascule propre via `eglMakeCurrent`, aucun conflit GLX/EGL).
- **Critères d'acceptation** :
  - Tests unitaires C++ sur la machine à états des surfaces (`visible`, `notice`, `aboveApplicationsOnly`, taille).
  - Test de smoke sur Sway headless (`WLR_BACKENDS=headless`, voir `docs/monorepo.md`) : création fenêtre principale + surface layer-shell + unmap propre.

---

### Vague E2 — `FlutterEngine` multi-vues, Entrées & MethodChannel (dépend de E1)

#### Tâche E2.1 — `EngineHost` : boucle `epoll`, `FlutterCompositor` multi-vues & Vsync *(prêt)*
- **Périmètre** :
  - `EngineHost` (`engine_host.cc`) gère `FlutterEngine` avec `FlutterRendererConfig` (OpenGL/EGL) et `FlutterCompositor` multi-vues (`FlutterEngineAddView` à la demande pour le Guide).
  - Boucle principale unique **`epoll`** qui multiplexe :
    - `wayland_fd`, `x11_fd` (si actif), `timerfd` (task runner Flutter via `FlutterTaskRunnerDescription`), `eventfd` (réveil inter-threads).
    - **0 % CPU au repos** (dort dans `epoll_wait` sans timeout tant qu'aucune tâche/frame n'est planifiée).
  - **Rendu strictement par vue** :
    - Si `view_id` est masqué (`!visible`), le callback `present_view_callback` ne fait pas `eglSwapBuffers` et `wl_surface` reste unmapped.
    - Synchronisation Vsync : `wl_surface_frame` sur Wayland ; `eglSwapInterval(1)` sur X11.
- **Critères d'acceptation** :
  - `EngineHost` rend la vue principale et ajoute/affiche/masque la vue Guide dynamiquement sans fuite EGL ni crash.
  - Mesure `epoll_wait` : 0 réveil/s quand l'accueil est au repos (après fin de pulsation `FocusFrame`).

#### Tâche E2.2 — Canal `switch_launcher/guide_window` & Entrées (clavier/tactile) *(prêt)*
- **Périmètre** :
  - Implémenter dans `channels.cc` le décodeur/encodeur `StandardMethodCodec` minimal (uniquement les types utilisés : `null`, `bool`, `int32/64`, `string`, `MethodCall`, `SuccessEnvelope`, `ErrorEnvelope`) et enregistrer `switch_launcher/guide_window` avec les 5 méthodes exactes de [guide_window.dart](file:///home/thomas/projets/switch_launcher/lib/src/app/guide_window.dart) :
    - `create` → retourne `int` (`view_id = 1`)
    - `aboveApplicationsOnly` → retourne `bool` (`true` en mode hybride Gamescope)
    - `show` / `showNotice` / `hide` → pilote `SurfaceBackend::setVisible(...)`
  - Implémenter `input_router.cc` :
    - Clavier Wayland (`wl_keyboard` + `xkbcommon`) et X11 (`KeyPress`/`KeyRelease`) → `FlutterEngineSendKeyEvent` (avec `view_id`).
    - Tactile (`wl_touch`) et pointeur (`wl_pointer` / X11 `ButtonPress`/`MotionNotify`) → `FlutterEngineSendPointerEvent` (avec `view_id`).
    - Note : la manette continue de passer par `InputPlumber` / `evdev` côté Dart (en Phase 1).
  - Côté Dart : possibilité de désactiver `SurfaceTrace` quand le runner annonce qu'il n'en a pas besoin (ou le garder no-op si l'embedder unmappe proprement).
- **Critères d'acceptation** :
  - Tests unitaires C++ du codec `StandardMethodCodec` (round-trip sur les 5 méthodes + enveloppes d'erreur).
  - L'application Flutter complète démarre dans `switch_launcher_embedder` sous Sway headless : navigation clavier, ouverture/fermeture Guide, toucher fonctionnels.

---

### Vague E3 — Benchmark & Validation cible (dépend de E2)

#### Tâche E3.1 — Étendre `tool/overlay_bench/` (GTK vs Embedder) *(prêt)*
- **Périmètre** :
  - Ajouter un mode `--embedder` à `tool/overlay_bench/run.sh` pour comparer côte à côte sur Sway headless (2560×1600) :
    - FPS, raster médian & p95 (accueil + overlay animé), RSS mémoire, nombre de frames sur vue cachée.
  - Documenter les mesures dans `docs/guide-window.md`.

#### Tâche E3.2 — Déploiement opt-in Bazzite (`deploy/install.sh`) & validation Legion Go *(validé sur Legion Go le 23/12/2026)*
- **Périmètre** :
  - Cible opt-in `deploy/install.sh bazzite-embedder` et `docs/legion_go_runbook.md` documentés (récupération de `libflutter_engine.so` release via `ardera/flutter-ci`).
  - **Décision technique issue du test cible (23/12/2026)** : `--backend gamescope` utilise `X11EglBackend` unifié (un seul `EGLDisplay`/`EGLContext` avec visuel ARGB32 `Depth: 32`, `_NET_WM_PID` et `STEAM_OVERLAY=1/0`) plutôt que `HybridGamescopeBackend`, car Flutter ne partage pas ses FBO `GlBackingStore` entre deux `EGLDisplay` séparés (X11 + Wayland).
  - **Résultats mesurés sur Legion Go (2560×1600, release)** :
    1. Accueil @ 144 Hz : `build p95 0,5–0,8 ms`, **`raster p95 1,8 ms`** (cible < 4 ms atteinte, contre 25–40 ms sur GTK/X11).
    2. Menu rapide & Guide en surimpression sur jeu (`local:nightjar`) : transparence ARGB32 fonctionnelle, ouverture/fermeture stables.
  - Reste à faire avant bascule par défaut : tests prolongés (retour accueil après jeu, veille/réveil) puis retrait des points 1 et 2 de `BUGS.md`.

---

## 5. Phase 2 — Daemon système (`native/daemon/`) + Mini-OSD natif

> **Avancement** : Vagues **D1–D3 prêtes côté code/tests** (spécification IPC v1 + `launcher_daemon_client`, `LifecycleControllerPort`, `DaemonLifecycleController` et sélection opt-in via `SWITCH_LAUNCHER_DAEMON_SOCK`, serveur C++20 `native/daemon/`, unité systemd `deploy/systemd/switch-launcherd.service` et mini-OSD SHM). **Reste à faire** : validation matérielle sur la Legion Go avant activation par défaut.

**But** : sortir le cycle de vie, les cgroups, l'input global et les OSD du process Flutter pour atteindre **< 6 Mo RSS en jeu**, **0 réveil Flutter sur OSD**, et **zéro jeu gelé orphelin**.

> **Important** : la Phase 2 est **indépendante** de la Phase 1 (elle fonctionne aussi bien avec le runner GTK qu'avec l'embedder EGL), mais il est recommandé de l'exécuter après E3 pour profiter d'un socle C++20/CMake déjà rodé.

### Vague D1 — Protocole IPC & Contrats Dart (parallélisable)

#### Tâche D1.1 — Spécification & codec IPC (`docs/daemon-ipc.md` + `packages/launcher_daemon_client/`)
- **Périmètre** :
  - Définir un protocole simple et versionné sur socket Unix (`$XDG_RUNTIME_DIR/switch-launcher/daemon.sock`) :
    - Framing : `uint32_t` big-endian (longueur) + payload JSON UTF-8 (facile à déboguer, < 10 µs pour des messages < 2 Ko ; zéro dépendance externe).
    - **Requêtes Front → Daemon** (`id`, `cmd`, `params`) :
      - `hello` (version protocole) → renvoie l'état complet courant (`LifecycleSnapshot`, `activeApp`, `osd`, `inputState`, `capabilities`).
      - `launch` (`ApplicationLaunchSpec`, `id`, `title`), `cancelPendingLaunch`
      - `guide`, `openGuideMenu`, `retainAtLauncher`, `returnToSession`, `closeActive`
      - `openQuickMenu`, `closeQuickMenu`
      - `setVolume`, `setBrightness`, `showOsd` (`kind`, `level` / `text`, `severity`)
      - `updateOptions` (`launchTimeoutMs`, `closeTimeoutMs`, `closeSteamAfterGame`)
    - **Événements Daemon → Front** (`event`, `data`) :
      - `snapshot` (`LifecycleSnapshot` complet — émis uniquement sur changement réel)
      - `signal` (`ControllerSignal` : `launching`, `guideMenu`, `pausedOverlay`, `home`, `error`)
      - `error` (`LifecycleErrorKind`, `title`, `detail`)
      - `nav` (`NavEvent` : touches manette filtrées pour le front uniquement quand le front a la main)
      - `guidePressed` / `quickMenuPressed` / `activity`
  - Créer le package Dart pur `packages/launcher_daemon_client/` (déclaré dans le `workspace:` racine) qui implémente le client socket asynchrone + reconnexion automatique (attention `AGENTS.md` : **aucun vrai socket Unix dans un test** — injecter le transport `Stream<Uint8List>` / `StreamSink<List<int>>` dans les tests !).
- **Critères d'acceptation** :
  - `docs/daemon-ipc.md` écrit.
  - Tests unitaires Dart du framing, requêtes/réponses, reconnexion et désérialisation dans `packages/launcher_daemon_client/`.

#### Tâche D1.2 — Abstraction `LifecycleControllerPort` côté app Flutter
- **Périmètre** :
  - Extraire une interface `LifecycleControllerPort` de la surface publique utilisée par `ShellController`, `SessionFollower`, `HomeContainer`, `compositor_providers.dart` (actuellement typée directement sur `AppController`).
  - `AppController` existant implémente `LifecycleControllerPort` (mode intégré / tests / Windows).
  - `DaemonLifecycleController` implémente `LifecycleControllerPort` via `launcher_daemon_client`.
  - Sélection unique dans `lib/src/providers/compositor_providers.dart` : si `SWITCH_LAUNCHER_DAEMON_SOCK` (ou le socket par défaut) répond au démarrage → mode daemon ; sinon repli transparent sur `AppController` intégré.
- **Critères d'acceptation** :
  - `dart run tool/check.dart` 100 % vert.
  - Un test widget avec faux `DaemonLifecycleController` valide le flux complet `launch → guide → retain → resume → close`.

---

### Vague D2 — Cœur du Daemon C++20 (`native/daemon/`) (dépend de D1.1)

#### Tâche D2.1 — `ProcessCgroup` + `LifecycleFsm` en C++20
- **Périmètre** :
  - Porter la logique de `lib/src/lifecycle/` dans `native/daemon/src/` :
    - `process_cgroup.cc` : `fork`/`setsid`/`execve` (sans shell), création scope systemd via D-Bus (`org.freedesktop.systemd1.Manager.StartTransientUnit`, `BindsTo=switch-launcherd.service`), gel/dégel via `/sys/fs/cgroup/.../cgroup.freeze` (repli `kill(-pgid, SIGSTOP/SIGCONT)`), arrêt `SIGTERM` → `SIGKILL` + `cgroup.kill`, surveillance de fin via `pidfd_open` intégré à `epoll` (0 polling), lecture CPU/mémoire cgroup.
    - `lifecycle_fsm.cc` : même machine à états exacte que `docs/SPEC.md` § 6.2 (`stopped → starting → running → pausing → paused → resuming → running`, `stopping`, `failed`), gestion `GuideInputCoordinator` (single-flight + génération) et `OverlayCoordinator`.
  - Plus besoin de `FilePausedSessionStore` pour les crashs UI : si le client Flutter se déconnecte du socket, le daemon maintient la session intacte ; si le jeu était pausé et que le front ne revient pas sous N secondes (configurable, ex. 10 s), le daemon peut reprendre le jeu proprement.
- **Critères d'acceptation** :
  - Suite de tests C++ (`ctest`) couvrant toutes les transitions de la matrice `SPEC.md` § 6.12 bis avec mocks de process et compositeur.

#### Tâche D2.2 — Compositeurs (Gamescope X11 / Sway IPC) & Input global dans le daemon
- **Périmètre** :
  - `compositor_gamescope.cc` : portage direct de `GamescopeCompositor` + `X11SessionGroup` (multi-XWayland `STEAM_MULTIPLE_XWAYLANDS=1`, `GAMESCOPECTRL_BASELAYER_APPID`, `STEAM_GAME`, `_NET_WM_PID`, `GAMESCOPE_FOCUSED_WINDOW`), intégré à l'`epoll` du daemon.
  - `compositor_sway.cc` : client IPC Sway (`magic "i3-ipc"`, `SUBSCRIBE ["window"]`, `GET_TREE`, `RUN_COMMAND`), intégré à l'`epoll`.
  - `input_global.cc` :
    - Mode InputPlumber (D-Bus) : `InterceptMode`, `SetTargetDevices`, `SetInterceptActivation`, écoute `InputEvent`, reconnexion sur `NameOwnerChanged`/`InterfacesAdded`.
    - Mode evdev Linux (`poll` dans `epoll` + `inotify` sur `/dev/input` + `EVIOCGRAB` sur isolation).
    - Routage : ne relaie `NavEvent` sur le socket IPC que lorsqu'une surface du front est active (accueil, paramètres, Guide, menu rapide). En jeu, **0 octet envoyé sur le socket**, Flutter ne se réveille jamais !
- **Critères d'acceptation** :
  - Test d'intégration sur Sway headless : lancement d'une fausse appli, association fenêtre, `SIGSTOP`/`SIGCONT`, déconnexion/reconnexion du client IPC sans perdre la session.

---

### Vague D3 — Mini-OSD natif & Mise en veille du front (dépend de D2)

#### Tâche D3.1 — Mini-OSD Wayland SHM (`native/daemon/src/osd_wayland.cc`)
- **Périmètre** :
  - Surface `zwlr_layer_shell_v1` dédiée (`layer = OVERLAY`, ancrée haut-gauche pour volume/luminosité ou bas-centre pour alerte batterie, `keyboard_interactivity = NONE`, `wl_region` d'entrée **vide** pour laisser passer tous les clics/touches au jeu).
  - Rendu CPU léger via `wl_shm` + **Cairo** (déjà installé : `cairo 1.16.0`) :
    - Barre de volume / luminosité (identique visuellement à `LevelOsdLayer`, coin haut-gauche, auto-hide 1,5 s via `timerfd`).
    - Toast d'alerte batterie faible (bas-centre, auto-hide 4 s).
  - Surface créée à la demande et unmappée (`wl_surface_attach(null)`) dès expiration du timer → **0 GPU, 0 réveil Flutter, < 1 ms CPU par cran de volume**.
  - Côté Dart : en mode daemon, `lowBatteryAlertsProvider` et `LevelOsdLayer` (quand `applicationOnScreenProvider == true`) délèguent au daemon (`showOsd`) au lieu d'ouvrir la `FlView` Guide en mode `notice`.
- **Critères d'acceptation** :
  - Test sur Sway headless : affichage volume 45 %, luminosité, alerte batterie, disparition automatique après 1,5 s sans réveiller Flutter.

#### Tâche D3.2 — Unité systemd `switch-launcherd` & Mode veille profonde du front
- **Périmètre** :
  - Unité user systemd `deploy/systemd/switch-launcherd.service` + intégration dans `deploy/bazzite/` et `deploy/install.sh`.
  - Stratégie mémoire en jeu (deux paliers configurables) :
    1. **Palier 1 (défaut)** : front Flutter reste résident mais **0 frame**, surfaces unmappées, `imageCache` purgé, aucun flux IPC reçu pendant le jeu → 0 % CPU/GPU, retour instantané (< 16 ms) à l'appui Guide.
    2. **Palier 2 (optionnel `hibernate_ui_in_game = true`)** : après 60 s en jeu sans ouverture de menu, le daemon peut suspendre ou fermer le front et le relancer sur appui Guide (à activer uniquement si le cold-start de l'embedder EGL est mesuré < 300 ms sur la Legion Go).
  - Mesure finale sur Legion Go (RAM, CPU, FPS en jeu, latence ouverture Guide/Quick Menu, latence OSD volume).

---

## 6. Orchestration pour agents Helium

### Graphe des dépendances

```mermaid
flowchart LR
  subgraph Phase1["Phase 1 — Embedder EGL/Wayland"]
    E11[E1.1 Engine + CMake] --> E21[E2.1 EngineHost + epoll]
    E12[E1.2 SurfaceBackends] --> E21
    E21 --> E22[E2.2 Channels + Input]
    E22 --> E31[E3.1 Bench]
    E22 --> E32[E3.2 Deploy & Legion Go]
  end

  subgraph Phase2["Phase 2 — Daemon + Mini-OSD"]
    D11[D1.1 Spec + Client IPC] --> D12[D1.2 LifecycleControllerPort]
    D11 --> D21[D2.1 Process + FSM C++]
    D11 --> D22[D2.2 Compositor + Input C++]
    D21 --> D31[D3.1 Mini-OSD SHM]
    D22 --> D31
    D12 --> D32[D3.2 Systemd + Veille UI]
    D31 --> D32
  end
```

### Checklist de prompt pour chaque agent Helium
Pour lancer un agent sur une tâche (ex. `E1.1`, `E1.2`, `D1.1`...) :
1. **Un worktree/branche dédié** par tâche dans une même vague (`E1.1` // `E1.2`, `D2.1` // `D2.2`), fusion dans `main` entre deux vagues.
2. Lui fournir :
   - Le lien vers ce plan (`docs/plan/handheld_lowlevel_rework.md`) + la section exacte de sa tâche.
   - Rappel des règles `AGENTS.md` (notamment `export PATH="$HOME/flutter/bin:$PATH"`, zéro vrai socket Unix dans un test Dart, mise à jour de la doc dans le même commit).
   - Les commandes de validation exactes (`dart run tool/check.dart` et/ou `cmake --build` + `ctest`).
3. **Validation humaine / console** obligatoire aux jalons **E3.2** (embedder sur Legion Go) et **D3.2** (daemon + mini-OSD sur Legion Go) via `docs/legion_go_runbook.md` avant de passer en défaut.
