#include "guide_window.h"

#include "screen_fit.h"

#include <stdint.h>

#ifdef HAVE_GTK_LAYER_SHELL
#include <gtk-layer-shell.h>
#endif

#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

// How the Guide window is presented:
//  - LAYER_SHELL: a gtk-layer-shell overlay surface (Sway / wlroots).
//  - GAMESCOPE:   an ordinary fullscreen X11 window flagged with the
//                 STEAM_OVERLAY property, which gamescope composites above the
//                 running game (the way OpenGamepadUI draws its overlay).
typedef enum {
  GUIDE_MODE_LAYER_SHELL,
  GUIDE_MODE_GAMESCOPE,
} GuideMode;

struct _GuideWindow {
  GtkWindow* window;
  FlView* view;
  GuideMode mode;
  gboolean visible_requested;
  gboolean first_frame_received;
  // Passive notice: visible above the game without taking any input from it.
  gboolean notice;
  // Pending show / showNotice call waiting for the first frame.
  FlMethodCall* pending_show_call;
};

static void respond_success(FlMethodCall* call) {
  if (call == nullptr) return;
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond(call, response, &error)) {
    g_warning("Failed to answer Guide window call: %s", error->message);
  }
}

static void resolve_pending_show(GuideWindow* guide) {
  FlMethodCall* call = guide->pending_show_call;
  guide->pending_show_call = nullptr;
  if (call == nullptr) return;
  respond_success(call);
  g_object_unref(call);
}

#ifdef GDK_WINDOWING_X11
// Writes STEAM_OVERLAY (CARDINAL, 32 bits): 1 = overlay displayed, 0 = hidden.
static void set_steam_overlay(GuideWindow* guide, gulong value) {
  GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(guide->window));
  if (gdk_window == nullptr) return;
  gdk_property_change(gdk_window, gdk_atom_intern("STEAM_OVERLAY", FALSE),
                      gdk_atom_intern("CARDINAL", FALSE), 32,
                      GDK_PROP_MODE_REPLACE,
                      reinterpret_cast<const guchar*>(&value), 1);
}
#endif

static void guide_present(GuideWindow* guide) {
  const gboolean notice = guide->notice;
#ifdef HAVE_GTK_LAYER_SHELL
  if (guide->mode == GUIDE_MODE_LAYER_SHELL) {
    gtk_layer_set_keyboard_mode(
        guide->window, notice ? GTK_LAYER_SHELL_KEYBOARD_MODE_NONE
                              : GTK_LAYER_SHELL_KEYBOARD_MODE_EXCLUSIVE);
  }
#endif
  gtk_window_set_accept_focus(guide->window, !notice);
  gtk_window_set_focus_on_map(guide->window, !notice);
  // An empty input region lets pointer and touch through to what is below;
  // NULL restores the whole surface.
  cairo_region_t* region = notice ? cairo_region_create() : nullptr;
  gtk_widget_input_shape_combine_region(GTK_WIDGET(guide->window), region);
  if (region != nullptr) cairo_region_destroy(region);
#ifdef GDK_WINDOWING_X11
  // Flagged before mapping, so gamescope never sees it as an ordinary window.
  if (guide->mode == GUIDE_MODE_GAMESCOPE) set_steam_overlay(guide, 1);
#endif
  gtk_widget_show(GTK_WIDGET(guide->window));
  if (!notice) gtk_widget_grab_focus(GTK_WIDGET(guide->view));
}

static void guide_first_frame_cb(FlView* view, GuideWindow* guide) {
  guide->first_frame_received = TRUE;

  // Do not mirror the runner's usual first-frame behaviour here. A secondary
  // view is created hidden; only an explicit Dart `show` request may reveal it.
  if (guide->visible_requested) {
    guide_present(guide);
    resolve_pending_show(guide);
  }
}

#ifdef HAVE_GTK_LAYER_SHELL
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
  GuideMode mode;
  // The Wayland display, when main.cc opened one beside X11.
  if (screen_fit_under_gamescope(gdk_display_get_default())) {
    mode = GUIDE_MODE_GAMESCOPE;
  } else {
#ifndef HAVE_GTK_LAYER_SHELL
    (void)engine;
    (void)main_window;
    return nullptr;
#else
    if (!gtk_layer_is_supported()) {
      g_warning("gtk-layer-shell is not supported by this display backend");
      return nullptr;
    }
    mode = GUIDE_MODE_LAYER_SHELL;
#endif
  }

  GuideWindow* guide = g_new0(GuideWindow, 1);
  guide->window = GTK_WINDOW(gtk_window_new(GTK_WINDOW_TOPLEVEL));
  guide->mode = mode;
  guide->visible_requested = FALSE;
  guide->first_frame_received = FALSE;

  if (mode == GUIDE_MODE_GAMESCOPE) {
    // Plain X11 toplevel sized to the output: gamescope has no window
    // manager to do it. No layer-shell.
    screen_fit_to_monitor(guide->window);
  }
#ifdef HAVE_GTK_LAYER_SHELL
  else {
    // Layer-shell must be initialized before the window is realized.
    // Anchoring all four edges makes this a compositor-sized transparent
    // surface without reserving any layout space for it.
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
    // A monitor of the X11 display means nothing on this one.
    if (gtk_widget_get_display(GTK_WIDGET(main_window)) ==
        gdk_display_get_default()) {
      gtk_layer_set_monitor(guide->window, monitor_for_window(main_window));
    }
  }
#else
  (void)main_window;
#endif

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
  if (gtk_widget_get_display(GTK_WIDGET(main_window)) !=
      gdk_display_get_default()) {
    screen_fit_release_gl_around_paint(GTK_WIDGET(guide->window));
  }

#ifdef GDK_WINDOWING_X11
  // Realized but unmapped: declare the overlay hidden from the start.
  if (mode == GUIDE_MODE_GAMESCOPE) set_steam_overlay(guide, 0);
#endif

  return guide;
}

int64_t guide_window_view_id(GuideWindow* window) {
  return window == nullptr ? -1 : fl_view_get_id(window->view);
}

gboolean guide_window_above_applications_only(GuideWindow* window) {
  return window != nullptr && window->mode == GUIDE_MODE_LAYER_SHELL &&
         g_getenv("GAMESCOPE_WAYLAND_DISPLAY") != nullptr;
}

static void guide_request(GuideWindow* window, gboolean notice,
                          FlMethodCall* method_call) {
  if (window == nullptr) {
    respond_success(method_call);
    return;
  }
  window->notice = notice;
  window->visible_requested = TRUE;
  if (window->first_frame_received) {
    guide_present(window);
    resolve_pending_show(window);
    respond_success(method_call);
    return;
  }
  // Replacing a previous pending show: answer it so Dart never hangs.
  resolve_pending_show(window);
  if (method_call != nullptr) {
    window->pending_show_call = FL_METHOD_CALL(g_object_ref(method_call));
  }
  // Do not call gtk_window_present(): it maps the toplevel immediately and
  // can expose a blank secondary surface before Flutter has attached the
  // shared-engine view. The first-frame callback performs the actual map.
}

void guide_window_show(GuideWindow* window, FlMethodCall* method_call) {
  guide_request(window, FALSE, method_call);
}

void guide_window_show_notice(GuideWindow* window, FlMethodCall* method_call) {
  guide_request(window, TRUE, method_call);
}

void guide_window_hide(GuideWindow* window) {
  if (window == nullptr) return;
  window->visible_requested = FALSE;
  resolve_pending_show(window);
#ifdef GDK_WINDOWING_X11
  if (window->mode == GUIDE_MODE_GAMESCOPE) set_steam_overlay(window, 0);
#endif
  gtk_widget_hide(GTK_WIDGET(window->window));
}

void guide_window_free(GuideWindow* window) {
  if (window == nullptr) return;
  g_clear_object(&window->pending_show_call);
  gtk_widget_destroy(GTK_WIDGET(window->window));
  g_free(window);
}
