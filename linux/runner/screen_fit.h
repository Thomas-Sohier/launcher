#ifndef RUNNER_SCREEN_FIT_H_
#define RUNNER_SCREEN_FIT_H_

#include <gtk/gtk.h>

G_BEGIN_DECLS

/**
 * TRUE in a gamescope session: GTK on X11 (XWayland) with
 * GAMESCOPE_WAYLAND_DISPLAY set.
 */
gboolean screen_fit_under_gamescope(void);

/**
 * Sizes [window] to its monitor and keeps it so when the screen changes
 * (external display, rotation). gamescope has no window manager that would
 * maximize a client: a window keeps the size it asks for (the runner's default
 * 1280x720) and gamescope letterboxes it, so a 16:10 screen showed a 16:9
 * launcher. Under Sway the compositor configuration does this instead.
 */
void screen_fit_to_monitor(GtkWindow* window);

G_END_DECLS

#endif  // RUNNER_SCREEN_FIT_H_
