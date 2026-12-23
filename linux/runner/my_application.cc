#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "guide_window.h"
#include "screen_fit.h"
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlView* view;
  GuideWindow* guide_window;
  FlMethodChannel* guide_channel;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when the main Flutter frame is received. The Guide view has its own
// callback in guide_window.cc and must never be shown by this runner callback.
static void first_frame_cb(FlView* view, MyApplication* self) {
  if (view == self->view) {
    gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
  }
}

static void guide_method_call_cb(FlMethodChannel* channel,
                                 FlMethodCall* method_call,
                                 gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (g_strcmp0(method, "create") == 0) {
    if (self->guide_window == nullptr) {
      self->guide_window = guide_window_new(fl_view_get_engine(self->view),
                                            GTK_WINDOW(gtk_widget_get_toplevel(
                                                GTK_WIDGET(self->view))));
    }
    if (self->guide_window == nullptr) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "unsupported",
          "no overlay available: needs gtk-layer-shell (Wayland) or a gamescope X11 session",
          nullptr));
    } else {
      g_autoptr(FlValue) result =
          fl_value_new_int(guide_window_view_id(self->guide_window));
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
    }
  } else if (g_strcmp0(method, "show") == 0 ||
             g_strcmp0(method, "showNotice") == 0) {
    if (self->guide_window == nullptr) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "not-created", "The Guide window has not been created", nullptr));
    } else {
      if (g_strcmp0(method, "showNotice") == 0) {
        guide_window_show_notice(self->guide_window, method_call);
      } else {
        guide_window_show(self->guide_window, method_call);
      }
      // Answered by guide_window once the first frame is presented.
      return;
    }
  } else if (g_strcmp0(method, "aboveApplicationsOnly") == 0) {
    g_autoptr(FlValue) result = fl_value_new_bool(
        guide_window_above_applications_only(self->guide_window));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(method, "hide") == 0) {
    guide_window_hide(self->guide_window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond(method_call, response, &error)) {
    g_warning("Failed to answer Guide window call: %s", error->message);
  }
}

static void create_channels(MyApplication* self) {
  FlEngine* engine = fl_view_get_engine(self->view);
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();

  self->guide_channel = fl_method_channel_new(
      messenger, "switch_launcher/guide_window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->guide_channel, guide_method_call_cb, self, nullptr);
}

// The default display is gamescope's Wayland socket (see main.cc): the main
// window goes to X11, where gamescope can focus it. NULL when it already does.
static GdkScreen* x11_screen_beside_overlay() {
  if (g_strcmp0(g_getenv("SWITCH_LAUNCHER_WAYLAND_OVERLAY"), "1") != 0 ||
      g_getenv("GAMESCOPE_WAYLAND_DISPLAY") == nullptr) {
    return nullptr;
  }
#ifdef GDK_WINDOWING_X11
  if (GDK_IS_X11_DISPLAY(gdk_display_get_default())) return nullptr;
  gdk_set_allowed_backends("x11");
  GdkDisplay* display = gdk_display_open(g_getenv("DISPLAY"));
  if (display != nullptr) return gdk_display_get_default_screen(display);
#endif
  g_warning("Wayland overlay: no X11 display for the main window");
  return nullptr;
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  GdkScreen* x11_screen = x11_screen_beside_overlay();
  if (x11_screen != nullptr) gtk_window_set_screen(window, x11_screen);

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "Switch Launcher");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "Switch Launcher");
  }

  gtk_window_set_default_size(window, 1280, 720);
  if (screen_fit_under_gamescope(
          gtk_widget_get_display(GTK_WIDGET(window)))) {
    screen_fit_to_monitor(window);
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  self->view = view;
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect(view, "first-frame", G_CALLBACK(first_frame_cb), self);
  gtk_widget_realize(GTK_WIDGET(view));
  if (x11_screen != nullptr) {
    screen_fit_release_gl_around_paint(GTK_WIDGET(window));
  }

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  create_channels(self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  guide_window_free(self->guide_window);
  self->guide_window = nullptr;
  g_clear_object(&self->guide_channel);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // The Wayland xdg-shell `app_id` (what Sway matches on via
  // `assign [app_id="fl_launcher"]`, Annexe A) is taken from the program name
  // under GDK-Wayland. "fl_launcher" is not a valid D-Bus application id (no
  // dot), so we set it as the prgname and leave the GApplication id NULL to
  // avoid a runtime warning. Keep this value in sync with `launcher_app_id`
  // in config.toml and the Sway `assign`/`for_window` rules.
  //
  // NOTE (spec A.5): confirm the resolved app_id on the target with
  //   swaymsg -t get_tree | grep app_id
  // and adjust here + config.toml + deploy/sway/config if it differs.
  g_set_prgname("fl_launcher");

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", nullptr, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
