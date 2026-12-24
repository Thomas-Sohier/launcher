# Plan — Rework bas niveau pour handheld (Embedder natif + mini-OSD)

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

| Métrique | Aujourd'hui | Cible après Phase 1 |
|---|---|---|
| Raster p95 Accueil (2560×1600, Gamescope) | 25–40 ms | **< 4 ms** (zéro `glReadPixels`) |
| Raster p95 Overlay en jeu (10 W) | 2,8 ms (hack GLX/EGL) | **< 3 ms** (EGL pur, sans hack) |
| Frames soumises sur vue cachée | 0 (filtré Dart) + `SurfaceTrace` | **0 natif** (surface unmapped, sans `SurfaceTrace`) |
| Réveils Flutter pour OSD volume/lum/batterie en jeu | Oui (`FlView` + Dart) | **0** avec le mini-OSD natif (§ 5) |
| Empreinte RAM en jeu | ~200 Mo (monolithe) | ~120 Mo (sans GTK + cache purgé) |

---

## 2. Règles non négociables pour les agents Helium

1. **Zéro régression** : le runner GTK3 (`linux/`) et `AppController` Dart restent fonctionnels et compilables jusqu'à validation complète sur la Legion Go. Toute nouvelle brique vit dans `native/` (C++20) ou derrière un `*Port` Dart.
2. **Contrats d'abord (`AGENTS.md`)** : aucun `Platform.is…` ni FFI hors des packages/providers dédiés ; repli propre pour les tests headless et Windows.
3. **Validation obligatoire à chaque tâche** :
   - Côté Dart : `export PATH="$HOME/flutter/bin:$PATH" && dart run tool/check.dart` (0 erreur format/analyze/tests).
   - Côté C++ : `dart run tool/check.dart` construit (`build/check/daemon`, `build/check/embedder`) et lance les tests ctest, avec `-Wall -Wextra -Werror`.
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

  daemon/                       # mini-OSD (switch-launcherd) + helper batterie Legion Go
    CMakeLists.txt
    src/
      main.cc                   # boucle epoll (signaux, socket IPC, Wayland, timer OSD)
      ipc_server.cc/.h          # serveur du socket Unix (--socket)
      protocol.cc/.h            # framing u32 + JSON (hello, showOsd)
      osd_wayland.cc/.h         # Mini-OSD SHM + Cairo sur zwlr-layer-shell-v1
      legion_go_battery*.cc/.h  # binaire switch-launcher-legion-battery
    tests/                      # protocole/IPC, OSD, batterie
```

---

## 4. Phase 1 — Embedder natif EGL/Wayland sans GTK (`native/embedder/`)

> **Avancement** : Vagues **E1–E3 prêtes** (socle CMake/engine, backends EGL Wayland/X11, `EngineHost` epoll multi-vues, canal `switch_launcher/guide_window` + entrées, `tool/overlay_bench/run.sh`, déploiement opt-in `deploy/install.sh bazzite-embedder` et documentation). **Reste à faire** : validation matérielle sur la Legion Go avant bascule par défaut.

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
  - `HybridGamescopeBackend` (accueil X11 + Guide layer-shell) a été essayé puis
    **retiré** : avec deux `EGLDisplay`, les FBO de Flutter ne sont pas partagés
    et la surimpression reste transparente (voir la décision technique plus bas).
- **Critères d'acceptation** :
  - Tests unitaires C++ sur la machine à états des surfaces (`visible`, `notice`, taille).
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
    - Synchronisation à l'écran : `vsync_callback` / `FlutterEngineOnVsync`, décidée par `FramePacer` (`frame_pacer.cc`) à la fréquence réelle de l'écran, annoncée par `FlutterEngineNotifyDisplayUpdate`. `wl_surface_frame` sur Wayland ; minuterie sur X11. `eglSwapInterval(0)` sur les deux : avec 1, une fenêtre X11 recouverte bloque le fil raster une seconde par image. Fait et mesuré sur Sway sans écran ; reste à valider sur la console.
- **Critères d'acceptation** :
  - `EngineHost` rend la vue principale et ajoute/affiche/masque la vue Guide dynamiquement sans fuite EGL ni crash.
  - Mesure `epoll_wait` : 0 réveil/s quand l'accueil est au repos (après fin de pulsation `FocusFrame`).

#### Tâche E2.2 — Canal `switch_launcher/guide_window` & Entrées (clavier/tactile) *(prêt)*
- **Périmètre** :
  - Implémenter dans `channels.cc` le décodeur/encodeur `StandardMethodCodec` minimal (uniquement les types utilisés : `null`, `bool`, `int32/64`, `string`, `MethodCall`, `SuccessEnvelope`, `ErrorEnvelope`) et enregistrer `switch_launcher/guide_window` avec les 5 méthodes exactes de [guide_window.dart](file:///home/thomas/projets/switch_launcher/lib/src/app/guide_window.dart) :
    - `create` → retourne `int` (`view_id = 1`)
    - `aboveApplicationsOnly` → retourne `bool`, toujours `false` : les deux backends dessinent aussi le Guide au-dessus de l'accueil
    - `show` / `showNotice` / `hide` → pilote `SurfaceBackend::setVisible(...)`
  - Implémenter `input_router.cc` :
    - Clavier Wayland (`wl_keyboard` + `xkbcommon`) et X11 (`KeyPress`/`KeyRelease`) → `FlutterEngineSendKeyEvent` (sans `view_id` : l'API clavier n'en a pas) puis `flutter/keyevent`.
    - Tactile (`wl_touch`) et pointeur (`wl_pointer` / X11 `ButtonPress`/`MotionNotify`) → `FlutterEngineSendPointerEvent` (avec `view_id`).
    - Note : la manette continue de passer par `InputPlumber` / `evdev` côté Dart (en Phase 1).
  - Côté Dart : possibilité de désactiver `SurfaceTrace` quand le runner annonce qu'il n'en a pas besoin (ou le garder no-op si l'embedder unmappe proprement).
- **Critères d'acceptation** :
  - Tests unitaires C++ du codec `StandardMethodCodec` (round-trip sur les 5 méthodes + enveloppes d'erreur).
  - L'application Flutter complète démarre dans `switch_launcher_embedder` sous Sway headless : navigation clavier, ouverture/fermeture Guide, toucher fonctionnels.

---

### Vague E3 — Benchmark & Validation cible (dépend de E2)

#### Tâche E3.1 — `tool/overlay_bench/` sur l'embedder *(prêt)*
- **Périmètre** :
  - `tool/overlay_bench/run.sh [--backend wayland|x11]` mesure l'embedder sur Sway headless (2560×1600) :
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

## 5. Phase 2 — Daemon système : **abandonnée sauf mini-OSD**

Le daemon devait reprendre le cycle de vie, les cgroups, le compositeur et
l'input global. Il a été écrit, jamais validé sur la console, puis retiré : c'était
une copie C++ du code Dart à maintenir en double, qui contournait
`EnhancedProcess` (ni MAKO, ni affinité CPU, ni échelle par jeu) et perdait la
tuile « En pause » (`active == null`). `AppController` est la seule
implémentation du cycle de vie.

Il reste le **mini-OSD** (`switch-launcherd`, `docs/daemon-ipc.md`) : surface
layer-shell SHM + Cairo, sans région d'entrée, démappée à l'expiration, lancée
par `start-embedder.sh`. Volume, luminosité et alerte batterie s'affichent en
jeu sans réveiller Flutter (`NativeOsdPort`). **Reste à faire** : validation sur
la Legion Go.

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
```

### Checklist de prompt pour chaque agent Helium
Pour lancer un agent sur une tâche (ex. `E1.1`, `E1.2`...) :
1. **Un worktree/branche dédié** par tâche dans une même vague (`E1.1` // `E1.2`), fusion dans `main` entre deux vagues.
2. Lui fournir :
   - Le lien vers ce plan (`docs/plan/handheld_lowlevel_rework.md`) + la section exacte de sa tâche.
   - Rappel des règles `AGENTS.md` (notamment `export PATH="$HOME/flutter/bin:$PATH"`, zéro vrai socket Unix dans un test Dart, mise à jour de la doc dans le même commit).
   - Les commandes de validation exactes (`dart run tool/check.dart` et/ou `cmake --build` + `ctest`).
3. **Validation humaine / console** obligatoire au jalon **E3.2** (embedder sur Legion Go) et pour le mini-OSD via `docs/legion_go_runbook.md` avant de passer en défaut.
