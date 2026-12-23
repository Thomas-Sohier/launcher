#ifndef FLUTTER_GUIDE_WINDOW_H_
#define FLUTTER_GUIDE_WINDOW_H_

#include <gtk/gtk.h>

#include <flutter_linux/flutter_linux.h>

G_BEGIN_DECLS

typedef struct _GuideWindow GuideWindow;

/**
 * Creates the secondary Flutter view and its layer-shell host.
 *
 * Under a gamescope session (X11 display + GAMESCOPE_WAYLAND_DISPLAY) the host
 * is a plain fullscreen X11 window carrying the STEAM_OVERLAY property (1 when
 * shown, 0 when hidden); otherwise it is a gtk-layer-shell surface.
 *
 * Returns NULL when neither mode applies (no gamescope, no layer-shell) or when the
 * native dependency is not available at build time. The caller keeps the
 * returned object until application shutdown.
 */
GuideWindow* guide_window_new(FlEngine* engine, GtkWindow* main_window);

/** Returns the Flutter view id to use with dart:ui's PlatformDispatcher. */
int64_t guide_window_view_id(GuideWindow* window);

/**
 * TRUE when the compositor only draws the window above other programs: gamescope
 * leaves out a layer-shell surface while its own client has the focus.
 */
gboolean guide_window_above_applications_only(GuideWindow* window);

/**
 * Requests visibility. The window is only shown after an explicit request.
 * If @method_call is non-NULL, responds to it once the first frame has been
 * presented (immediately if the first frame has already arrived).
 */
void guide_window_show(GuideWindow* window, FlMethodCall* method_call);

/**
 * Like guide_window_show, but takes no keyboard focus and lets pointer and
 * touch through: a toast above a running game.
 */
void guide_window_show_notice(GuideWindow* window, FlMethodCall* method_call);

/** Hides the window without destroying its Flutter view. */
void guide_window_hide(GuideWindow* window);

/** Destroys the GTK window and deregisters the secondary Flutter view. */
void guide_window_free(GuideWindow* window);

G_END_DECLS

#endif  // FLUTTER_GUIDE_WINDOW_H_
