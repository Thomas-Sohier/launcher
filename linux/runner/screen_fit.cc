#include "screen_fit.h"

#include <epoxy/egl.h>

#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

gboolean screen_fit_under_gamescope(GdkDisplay* display) {
#ifdef GDK_WINDOWING_X11
  const gchar* gamescope = g_getenv("GAMESCOPE_WAYLAND_DISPLAY");
  return gamescope != nullptr && gamescope[0] != '\0' && display != nullptr &&
         GDK_IS_X11_DISPLAY(display);
#else
  (void)display;
  return FALSE;
#endif
}

static void fit(GtkWindow* window) {
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  GdkMonitor* monitor = gdk_display_get_primary_monitor(display);
  if (monitor == nullptr) monitor = gdk_display_get_monitor(display, 0);
  if (monitor == nullptr) return;
  GdkRectangle geometry;
  gdk_monitor_get_geometry(monitor, &geometry);
  gtk_window_set_default_size(window, geometry.width, geometry.height);
  gtk_window_move(window, geometry.x, geometry.y);
  gtk_window_resize(window, geometry.width, geometry.height);
}

static void screen_changed_cb(GdkScreen* screen, gpointer user_data) {
  (void)screen;
  fit(GTK_WINDOW(user_data));
}

void screen_fit_to_monitor(GtkWindow* window) {
  gtk_window_set_decorated(window, FALSE);
  fit(window);
  gtk_window_fullscreen(window);
  GdkScreen* screen = gtk_window_get_screen(window);
  g_signal_connect_object(screen, "size-changed",
                          G_CALLBACK(screen_changed_cb), window,
                          static_cast<GConnectFlags>(0));
  g_signal_connect_object(screen, "monitors-changed",
                          G_CALLBACK(screen_changed_cb), window,
                          static_cast<GConnectFlags>(0));
}

// GDK only forgets its own context. Flutter also makes one current directly
// with EGL on this thread, when it prepares or frees a view: GLX then refuses
// the main window's, and GTK crashes drawing without a context.
static void release_gl() {
  gdk_gl_context_clear_current();
  if (eglGetCurrentContext() != EGL_NO_CONTEXT) {
    eglMakeCurrent(eglGetCurrentDisplay(), EGL_NO_SURFACE, EGL_NO_SURFACE,
                   EGL_NO_CONTEXT);
  }
}

static void release_gl_cb(GdkFrameClock* clock, gpointer user_data) {
  (void)clock;
  (void)user_data;
  release_gl();
}

void screen_fit_release_gl_around_paint(GtkWidget* widget) {
  release_gl();
  GdkFrameClock* clock = gtk_widget_get_frame_clock(widget);
  if (clock == nullptr) return;
  g_signal_connect(clock, "before-paint", G_CALLBACK(release_gl_cb), nullptr);
  g_signal_connect(clock, "after-paint", G_CALLBACK(release_gl_cb), nullptr);
}
