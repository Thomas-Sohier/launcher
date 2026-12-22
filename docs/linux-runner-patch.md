# Linux runner patch — setting the Sway `app_id`

Flutter's Linux desktop platform folder (`linux/`) is **generated**. In this
repo it has **already been generated and patched** (`flutter create
--platforms=linux .`), so the notes below are for reference / regeneration.

## 1. (Re)generate the platform folder — only if `linux/` is missing

```bash
flutter config --enable-linux-desktop
flutter create --platforms=linux .
```

This adds `linux/` (CMake + GTK runner) without touching `lib/`.

## 2. Set the Sway `app_id` to `fl_launcher`  ✅ already applied

Sway assigns the launcher to workspace 1 by `app_id`
(`assign [app_id="fl_launcher"] workspace number 1`, see `deploy/sway/config`).
Under GDK-Wayland the xdg-shell `app_id` comes from the **program name**, and
`fl_launcher` is not a valid D-Bus application id (it has no dot). So in
`linux/runner/my_application.cc`, `my_application_new()` was patched to:

```c
g_set_prgname("fl_launcher");                 // <- what Sway matches on
return MY_APPLICATION(g_object_new(my_application_get_type(),
                                   "application-id", nullptr,   // avoid warning
                                   "flags", G_APPLICATION_NON_UNIQUE, nullptr));
```

The window title is set to "Switch Launcher" (cosmetic).

> Verify the resolved id on the target with:
> `swaymsg -t get_tree | grep app_id`
> and, if it differs, update it here **and** `launcher_app_id` in `config.toml`
> **and** the Sway `assign`/`for_window` rules (spec Annexe A.5).

## 3. Guide layer-shell et reconstruction

Le runner ajoute `linux/runner/guide_window.cc/.h` au même moteur Flutter. La
fenêtre est une surface `gtk-layer-shell` ancrée aux quatre bords, couche
`overlay`, zone exclusive nulle, et n’est montrée qu’après la demande Dart
`create` puis `show`. Le `first-frame` secondaire ne l’affiche pas
automatiquement. Le canal `switch_launcher/guide_window` ne transporte que
`create`, `show` et `hide` ; la FSM et les actions restent dans Dart.

Après `flutter create --platforms=linux .`, réappliquer le `g_set_prgname`,
réajouter les deux fichiers Guide dans `linux/runner/CMakeLists.txt`, puis
vérifier le bloc `gtk-layer-shell-0` optionnel de `linux/CMakeLists.txt`.

## 4. Build

```bash
flutter pub get
flutter build linux --release
# bundle: build/linux/x64/release/bundle/switch_launcher
```

See `deploy/install.sh` for install steps.

## 3 bis. Guide sous gamescope (X11, `STEAM_OVERLAY`)

`linux/runner/guide_window.cc` contient deux chemins : layer-shell (Sway) et,
si `GDK_IS_X11_DISPLAY` + `GAMESCOPE_WAYLAND_DISPLAY`, une fenêtre X11 plein
écran portant `STEAM_OVERLAY` (voir `docs/guide-window.md`). Il utilise
`<gdk/gdkx.h>` (fourni par `gtk+-3.0`, aucune dépendance de build en plus ;
`gtk-layer-shell` reste optionnel).

gamescope n'a pas de gestionnaire de fenêtres qui agrandirait un client : une
fenêtre garde la taille demandée (1280×720 par défaut) et gamescope la met à
l'échelle avec des bandes noires (16:9 sur l'écran 16:10 de la Legion Go).
`linux/runner/screen_fit.cc/.h` dimensionne donc la fenêtre principale et la
fenêtre Guide sur leur moniteur, et les réajuste sur `size-changed` /
`monitors-changed`. Après régénération de `linux/`, réajouter
`screen_fit.cc` dans `linux/runner/CMakeLists.txt` et l'appel
`screen_fit_to_monitor(window)` (sous `screen_fit_under_gamescope`) après
`gtk_window_set_default_size` dans `my_application.cc`.

## Surimpression Wayland (option)

`main.cc` ouvre le socket Wayland de gamescope avant `g_application_run`,
`my_application.cc` place alors la fenêtre principale sur X11, et
`linux/CMakeLists.txt` demande `epoxy` (lié dans `linux/runner/CMakeLists.txt`)
pour libérer le contexte EGL de Flutter. Raisons : `docs/guide-window.md`.
