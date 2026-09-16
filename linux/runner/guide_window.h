#ifndef FLUTTER_GUIDE_WINDOW_H_
#define FLUTTER_GUIDE_WINDOW_H_

#include <gtk/gtk.h>

#include <flutter_linux/flutter_linux.h>

G_BEGIN_DECLS

typedef struct _GuideWindow GuideWindow;

/**
 * Creates the secondary Flutter view and its layer-shell host.
 *
 * Returns NULL when the compositor is not Wayland/layer-shell or when the
 * native dependency is not available at build time. The caller keeps the
 * returned object until application shutdown.
 */
GuideWindow* guide_window_new(FlEngine* engine, GtkWindow* main_window);

/** Returns the Flutter view id to use with dart:ui's PlatformDispatcher. */
int64_t guide_window_view_id(GuideWindow* window);

/** Requests visibility. The window is only shown after an explicit request. */
void guide_window_show(GuideWindow* window);

/** Hides the window without destroying its Flutter view. */
void guide_window_hide(GuideWindow* window);

/** Destroys the GTK window and deregisters the secondary Flutter view. */
void guide_window_free(GuideWindow* window);

G_END_DECLS

#endif  // FLUTTER_GUIDE_WINDOW_H_
