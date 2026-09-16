#include "guide_window.h"

#include <stdint.h>

#ifdef HAVE_GTK_LAYER_SHELL
#include <gtk-layer-shell.h>
#endif

struct _GuideWindow {
  GtkWindow* window;
  FlView* view;
  gboolean visible_requested;
  gboolean first_frame_received;
};

#ifdef HAVE_GTK_LAYER_SHELL
static void guide_first_frame_cb(FlView* view, GuideWindow* guide) {
  guide->first_frame_received = TRUE;

  // Do not mirror the runner's usual first-frame behaviour here. A secondary
  // view is created hidden; only an explicit Dart `show` request may reveal it.
  if (guide->visible_requested) {
    gtk_widget_show(GTK_WIDGET(guide->window));
    gtk_widget_grab_focus(GTK_WIDGET(guide->view));
  }
}

static GdkMonitor* monitor_for_window(GtkWindow* main_window) {
  GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(main_window));
  if (gdk_window != nullptr) {
    GdkDisplay* display = gdk_window_get_display(gdk_window);
    GdkMonitor* monitor = gdk_display_get_monitor_at_window(display, gdk_window);
    if (monitor != nullptr) {
      return monitor;
    }
  }

  GdkScreen* screen = gtk_window_get_screen(main_window);
  return gdk_display_get_primary_monitor(gdk_screen_get_display(screen));
}
#endif

GuideWindow* guide_window_new(FlEngine* engine, GtkWindow* main_window) {
#ifndef HAVE_GTK_LAYER_SHELL
  (void)engine;
  (void)main_window;
  return nullptr;
#else
  if (!gtk_layer_is_supported()) {
    g_warning("gtk-layer-shell is not supported by this display backend");
    return nullptr;
  }

  GuideWindow* guide = g_new0(GuideWindow, 1);
  guide->window = GTK_WINDOW(gtk_window_new(GTK_WINDOW_TOPLEVEL));
  guide->visible_requested = FALSE;
  guide->first_frame_received = FALSE;

  // Layer-shell must be initialized before the window is realized. Anchoring
  // all four edges makes this a compositor-sized transparent surface without
  // reserving any layout space for it.
  gtk_layer_init_for_window(guide->window);
  gtk_layer_set_namespace(guide->window, "switch-launcher-guide");
  gtk_layer_set_layer(guide->window, GTK_LAYER_SHELL_LAYER_OVERLAY);
  gtk_layer_set_anchor(guide->window, GTK_LAYER_SHELL_EDGE_TOP, TRUE);
  gtk_layer_set_anchor(guide->window, GTK_LAYER_SHELL_EDGE_RIGHT, TRUE);
  gtk_layer_set_anchor(guide->window, GTK_LAYER_SHELL_EDGE_BOTTOM, TRUE);
  gtk_layer_set_anchor(guide->window, GTK_LAYER_SHELL_EDGE_LEFT, TRUE);
  gtk_layer_set_exclusive_zone(guide->window, 0);
  gtk_layer_set_keyboard_mode(guide->window,
                              GTK_LAYER_SHELL_KEYBOARD_MODE_EXCLUSIVE);
  gtk_layer_set_monitor(guide->window, monitor_for_window(main_window));

  gtk_window_set_decorated(guide->window, FALSE);
  gtk_window_set_resizable(guide->window, FALSE);
  gtk_window_set_accept_focus(guide->window, TRUE);
  gtk_window_set_skip_taskbar_hint(guide->window, TRUE);
  gtk_window_set_skip_pager_hint(guide->window, TRUE);
  gtk_window_set_title(guide->window, "Switch Launcher Guide");

  GdkScreen* screen = gtk_window_get_screen(guide->window);
  GdkVisual* visual = gdk_screen_get_rgba_visual(screen);
  if (visual != nullptr) {
    gtk_widget_set_visual(GTK_WIDGET(guide->window), visual);
  }
  gtk_widget_set_app_paintable(GTK_WIDGET(guide->window), TRUE);

  guide->view = fl_view_new_for_engine(engine);
  GdkRGBA transparent = {0.0, 0.0, 0.0, 0.0};
  fl_view_set_background_color(guide->view, &transparent);
  gtk_widget_set_hexpand(GTK_WIDGET(guide->view), TRUE);
  gtk_widget_set_vexpand(GTK_WIDGET(guide->view), TRUE);
  gtk_container_add(GTK_CONTAINER(guide->window), GTK_WIDGET(guide->view));
  g_signal_connect(guide->view, "first-frame",
                   G_CALLBACK(guide_first_frame_cb), guide);

  // The child is realized so the existing engine can register/render the view,
  // while the toplevel remains hidden until guide_window_show().
  gtk_widget_show(GTK_WIDGET(guide->view));
  gtk_widget_realize(GTK_WIDGET(guide->window));
  gtk_widget_realize(GTK_WIDGET(guide->view));

  return guide;
#endif
}

int64_t guide_window_view_id(GuideWindow* window) {
  return window == nullptr ? -1 : fl_view_get_id(window->view);
}

void guide_window_show(GuideWindow* window) {
  if (window == nullptr) return;
#ifndef HAVE_GTK_LAYER_SHELL
  return;
#else
  window->visible_requested = TRUE;
  if (window->first_frame_received) {
    gtk_widget_show(GTK_WIDGET(window->window));
    gtk_widget_grab_focus(GTK_WIDGET(window->view));
  }
  // Do not call gtk_window_present(): it maps the toplevel immediately and
  // can expose a blank secondary surface before Flutter has attached the
  // shared-engine view. The first-frame callback performs the actual map.
#endif
}

void guide_window_hide(GuideWindow* window) {
  if (window == nullptr) return;
#ifndef HAVE_GTK_LAYER_SHELL
  return;
#else
  window->visible_requested = FALSE;
  gtk_widget_hide(GTK_WIDGET(window->window));
#endif
}

void guide_window_free(GuideWindow* window) {
  if (window == nullptr) return;
#ifdef HAVE_GTK_LAYER_SHELL
  gtk_widget_destroy(GTK_WIDGET(window->window));
  g_clear_object(&window->window);
#endif
  g_free(window);
}
