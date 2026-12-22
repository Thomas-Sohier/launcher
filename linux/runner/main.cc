#include "my_application.h"

#include <gtk/gtk.h>

// Prototype, off by default (SWITCH_LAUNCHER_WAYLAND_OVERLAY=1): under
// gamescope, makes its Wayland socket the default GDK display, so the in-game
// menu can be a layer-shell surface that Flutter fills without reading its
// pixels back. The main window stays on X11 (see my_application.cc): gamescope
// only gives the focus by application id to X11 windows.
//
// The environment is put back before Dart and the games it launches see it.
static void open_wayland_overlay_display() {
  const gchar* socket = g_getenv("GAMESCOPE_WAYLAND_DISPLAY");
  if (g_strcmp0(g_getenv("SWITCH_LAUNCHER_WAYLAND_OVERLAY"), "1") != 0 ||
      socket == nullptr || g_getenv("DISPLAY") == nullptr) {
    return;
  }
  g_autofree gchar* backend = g_strdup(g_getenv("GDK_BACKEND"));
  g_autofree gchar* wayland = g_strdup(g_getenv("WAYLAND_DISPLAY"));
  g_setenv("GDK_BACKEND", "wayland,x11", TRUE);
  g_setenv("WAYLAND_DISPLAY", socket, TRUE);
  if (!gtk_init_check(nullptr, nullptr)) {
    g_warning("Wayland overlay: no display could be opened");
  }
  if (backend != nullptr) {
    g_setenv("GDK_BACKEND", backend, TRUE);
  } else {
    g_unsetenv("GDK_BACKEND");
  }
  if (wayland != nullptr) {
    g_setenv("WAYLAND_DISPLAY", wayland, TRUE);
  } else {
    g_unsetenv("WAYLAND_DISPLAY");
  }
}

int main(int argc, char** argv) {
  g_autoptr(MyApplication) app = my_application_new();
  open_wayland_overlay_display();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
