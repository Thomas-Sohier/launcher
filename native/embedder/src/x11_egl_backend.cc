#include "x11_egl_backend.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>

#ifdef SWITCH_LAUNCHER_HAVE_XRANDR
#include <X11/extensions/Xrandr.h>
#endif

#ifdef SWITCH_LAUNCHER_HAVE_XI
#include <X11/extensions/XInput2.h>
#endif

#include <unistd.h>

#include <algorithm>
#include <cstring>

namespace switch_launcher::embedder {
namespace {

using EglGetPlatformDisplayFn = EGLDisplay (*)(EGLenum,
                                               void*,
                                               const EGLAttrib*);
using EglGetPlatformDisplayExtFn = EGLDisplay (*)(EGLenum,
                                                  void*,
                                                  const EGLint*);

EGLDisplay asEglDisplay(void* p) noexcept {
  return reinterpret_cast<EGLDisplay>(p);
}

EGLConfig asEglConfig(void* p) noexcept {
  return reinterpret_cast<EGLConfig>(p);
}

EGLContext asEglContext(void* p) noexcept {
  return reinterpret_cast<EGLContext>(p);
}

EGLSurface asEglSurface(void* p) noexcept {
  return reinterpret_cast<EGLSurface>(p);
}

EGLDisplay getX11EglDisplay(Display* display) noexcept {
  if (auto* fn = reinterpret_cast<EglGetPlatformDisplayFn>(
          eglGetProcAddress("eglGetPlatformDisplay"));
      fn != nullptr) {
    EGLDisplay dpy = fn(EGL_PLATFORM_X11_KHR, display, nullptr);
    if (dpy != EGL_NO_DISPLAY) {
      return dpy;
    }
  }
  if (auto* fn = reinterpret_cast<EglGetPlatformDisplayExtFn>(
          eglGetProcAddress("eglGetPlatformDisplayEXT"));
      fn != nullptr) {
    EGLDisplay dpy = fn(EGL_PLATFORM_X11_KHR, display, nullptr);
    if (dpy != EGL_NO_DISPLAY) {
      return dpy;
    }
  }
  return eglGetDisplay(reinterpret_cast<EGLNativeDisplayType>(display));
}

EGLContext createEsContext(EGLDisplay dpy,
                           EGLConfig cfg,
                           EGLContext share) noexcept {
  static constexpr EGLint kEs3Attribs[] = {
      EGL_CONTEXT_CLIENT_VERSION,
      3,
      EGL_NONE,
  };
  EGLContext ctx = eglCreateContext(dpy, cfg, share, kEs3Attribs);
  if (ctx != EGL_NO_CONTEXT) {
    return ctx;
  }
  static constexpr EGLint kEs2Attribs[] = {
      EGL_CONTEXT_CLIENT_VERSION,
      2,
      EGL_NONE,
  };
  return eglCreateContext(dpy, cfg, share, kEs2Attribs);
}

struct MotifWmHints {
  unsigned long flags;
  unsigned long functions;
  unsigned long decorations;
  long input_mode;
  unsigned long status;
};

constexpr unsigned long kMwmHintsDecorations = 1UL << 1;

}  // namespace

X11EglBackend::X11EglBackend(X11EglBackendOptions options)
    : options_(std::move(options)),
      tracker_(options_.above_applications_only) {}

X11EglBackend::~X11EglBackend() { shutdown(); }

bool X11EglBackend::initialize() {
  if (initialized_) {
    return true;
  }

  const char* dpy_name =
      options_.display_name.empty() ? nullptr : options_.display_name.c_str();
  display_ = XOpenDisplay(dpy_name);
  if (display_ == nullptr) {
    return false;
  }

  screen_ = DefaultScreen(display_);
  root_window_ = static_cast<unsigned long>(RootWindow(display_, screen_));
  internAtoms();

#ifdef SWITCH_LAUNCHER_HAVE_XRANDR
  int xrandr_error_base = 0;
  has_xrandr_ =
      XRRQueryExtension(display_, &xrandr_event_base_, &xrandr_error_base) != 0;
  if (has_xrandr_) {
    XRRSelectInput(display_, static_cast<Window>(root_window_),
                   RRScreenChangeNotifyMask);
  }
#endif

#ifdef SWITCH_LAUNCHER_HAVE_XI
  int xi_event_base = 0;
  int xi_error_base = 0;
  if (XQueryExtension(display_, "XInputExtension", &xi_opcode_,
                      &xi_event_base, &xi_error_base) != 0) {
    int xi_major = 2;
    int xi_minor = 2;
    if (XIQueryVersion(display_, &xi_major, &xi_minor) == Success &&
        (xi_major > 2 || (xi_major == 2 && xi_minor >= 2))) {
      has_xi_ = true;
    }
  }
#endif

  if (!initEgl()) {
    shutdown();
    return false;
  }

  initialized_ = true;
  return true;
}

bool X11EglBackend::initEgl() {
  EGLDisplay dpy = getX11EglDisplay(display_);
  if (dpy == EGL_NO_DISPLAY) {
    return false;
  }
  egl_display_ = dpy;

  EGLint major = 0;
  EGLint minor = 0;
  if (eglInitialize(dpy, &major, &minor) != EGL_TRUE) {
    egl_display_ = nullptr;
    return false;
  }

  if (eglBindAPI(EGL_OPENGL_ES_API) != EGL_TRUE) {
    return false;
  }

  static constexpr EGLint kConfigAttribs[] = {
      EGL_SURFACE_TYPE,    EGL_WINDOW_BIT,
      EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
      EGL_RED_SIZE,        8,
      EGL_GREEN_SIZE,      8,
      EGL_BLUE_SIZE,       8,
      EGL_ALPHA_SIZE,      8,
      EGL_NONE,
  };

  EGLint num_configs = 0;
  if (eglChooseConfig(dpy, kConfigAttribs, nullptr, 0, &num_configs) !=
          EGL_TRUE ||
      num_configs < 1) {
    return false;
  }

  std::vector<EGLConfig> configs(static_cast<size_t>(num_configs));
  if (eglChooseConfig(dpy, kConfigAttribs, configs.data(), num_configs,
                      &num_configs) != EGL_TRUE ||
      num_configs < 1) {
    return false;
  }

  // Prefer a 32-bit ARGB X11 visual so STEAM_OVERLAY composites with alpha.
  EGLConfig chosen_cfg = nullptr;
  EGLint chosen_visual_id = 0;
  for (int i = 0; i < num_configs; ++i) {
    EGLint vid = 0;
    if (eglGetConfigAttrib(dpy, configs[static_cast<size_t>(i)],
                           EGL_NATIVE_VISUAL_ID, &vid) != EGL_TRUE ||
        vid == 0) {
      continue;
    }
    XVisualInfo tmpl = {};
    tmpl.visualid = static_cast<VisualID>(vid);
    int vi_count = 0;
    XVisualInfo* vi = XGetVisualInfo(display_, VisualIDMask, &tmpl, &vi_count);
    const int depth = (vi != nullptr && vi_count > 0) ? vi->depth : 0;
    if (vi != nullptr) {
      XFree(vi);
    }
    if (chosen_cfg == nullptr) {
      chosen_cfg = configs[static_cast<size_t>(i)];
      chosen_visual_id = vid;
    }
    if (depth == 32) {
      chosen_cfg = configs[static_cast<size_t>(i)];
      chosen_visual_id = vid;
      break;
    }
  }
  if (chosen_cfg == nullptr || chosen_visual_id == 0) {
    return false;
  }
  egl_config_ = chosen_cfg;
  native_visual_id_ = chosen_visual_id;

  EGLContext ctx = createEsContext(dpy, chosen_cfg, EGL_NO_CONTEXT);
  if (ctx == EGL_NO_CONTEXT) {
    return false;
  }
  egl_context_ = ctx;

  EGLContext res_ctx = createEsContext(dpy, chosen_cfg, ctx);
  if (res_ctx == EGL_NO_CONTEXT) {
    return false;
  }
  egl_resource_context_ = res_ctx;
  return true;
}

void X11EglBackend::internAtoms() {
  atom_wm_protocols_ = XInternAtom(display_, "WM_PROTOCOLS", False);
  atom_wm_delete_window_ = XInternAtom(display_, "WM_DELETE_WINDOW", False);
  atom_net_wm_state_ = XInternAtom(display_, "_NET_WM_STATE", False);
  atom_net_wm_state_fullscreen_ =
      XInternAtom(display_, "_NET_WM_STATE_FULLSCREEN", False);
  atom_net_wm_window_type_ = XInternAtom(display_, "_NET_WM_WINDOW_TYPE", False);
  atom_net_wm_window_type_normal_ =
      XInternAtom(display_, "_NET_WM_WINDOW_TYPE_NORMAL", False);
  atom_net_wm_pid_ = XInternAtom(display_, "_NET_WM_PID", False);
  atom_motif_wm_hints_ = XInternAtom(display_, "_MOTIF_WM_HINTS", False);
  atom_steam_overlay_ = XInternAtom(display_, "STEAM_OVERLAY", False);
  atom_steam_game_ = XInternAtom(display_, "STEAM_GAME", False);
}

X11EglBackend::MonitorRect X11EglBackend::queryPrimaryMonitor() const {
  MonitorRect rect{
      .x = 0,
      .y = 0,
      .width = std::max(1, DisplayWidth(display_, screen_)),
      .height = std::max(1, DisplayHeight(display_, screen_)),
  };

#ifdef SWITCH_LAUNCHER_HAVE_XRANDR
  if (!has_xrandr_) {
    return rect;
  }

  XRRScreenResources* res =
      XRRGetScreenResourcesCurrent(display_, static_cast<Window>(root_window_));
  if (res == nullptr) {
    return rect;
  }

  RROutput target =
      XRRGetOutputPrimary(display_, static_cast<Window>(root_window_));
  auto read_output_rect = [&](RROutput output) -> bool {
    XRROutputInfo* info = XRRGetOutputInfo(display_, res, output);
    if (info == nullptr) {
      return false;
    }
    bool found = false;
    if (info->connection == RR_Connected && info->crtc != None) {
      XRRCrtcInfo* crtc = XRRGetCrtcInfo(display_, res, info->crtc);
      if (crtc != nullptr) {
        if (crtc->width > 0 && crtc->height > 0) {
          rect.x = crtc->x;
          rect.y = crtc->y;
          rect.width = static_cast<int>(crtc->width);
          rect.height = static_cast<int>(crtc->height);
          found = true;
        }
        XRRFreeCrtcInfo(crtc);
      }
    }
    XRRFreeOutputInfo(info);
    return found;
  };

  bool found = target != None && read_output_rect(target);
  if (!found) {
    for (int i = 0; i < res->noutput; ++i) {
      if (read_output_rect(res->outputs[i])) {
        break;
      }
    }
  }
  XRRFreeScreenResources(res);
#endif

  return rect;
}

bool X11EglBackend::createView(ViewId id, SurfaceRole role) {
  if (!initialized_ || views_.contains(id)) {
    return false;
  }

  XVisualInfo tmpl = {};
  tmpl.visualid = static_cast<VisualID>(native_visual_id_);
  int count = 0;
  XVisualInfo* vi = XGetVisualInfo(display_, VisualIDMask, &tmpl, &count);
  if (vi == nullptr || count < 1) {
    if (vi != nullptr) {
      XFree(vi);
    }
    return false;
  }

  const MonitorRect rect = queryPrimaryMonitor();
  const Colormap colormap =
      XCreateColormap(display_, static_cast<Window>(root_window_), vi->visual,
                      AllocNone);

  XSetWindowAttributes swa = {};
  swa.colormap = colormap;
  swa.border_pixel = 0;
  swa.background_pixel = 0;
  swa.event_mask = StructureNotifyMask | ExposureMask | KeyPressMask |
                   KeyReleaseMask | ButtonPressMask | ButtonReleaseMask |
                   PointerMotionMask | EnterWindowMask | LeaveWindowMask;

  const unsigned long mask =
      CWColormap | CWBorderPixel | CWBackPixel | CWEventMask;
  const Window win = XCreateWindow(
      display_, static_cast<Window>(root_window_), rect.x, rect.y,
      static_cast<unsigned int>(rect.width),
      static_cast<unsigned int>(rect.height), 0, vi->depth, InputOutput,
      vi->visual, mask, &swa);
  XFree(vi);

  if (win == 0) {
    XFreeColormap(display_, colormap);
    return false;
  }

  auto entry = std::make_unique<ViewEntry>();
  entry->id = id;
  entry->role = role;
  entry->window = static_cast<unsigned long>(win);
  entry->colormap = static_cast<unsigned long>(colormap);

  applyWindowHints(*entry, rect);

#ifdef SWITCH_LAUNCHER_HAVE_XI
  if (has_xi_) {
    XIEventMask evmask;
    unsigned char mask_bytes[XIMaskLen(XI_LASTEVENT)] = {};
    XISetMask(mask_bytes, XI_TouchBegin);
    XISetMask(mask_bytes, XI_TouchUpdate);
    XISetMask(mask_bytes, XI_TouchEnd);
    evmask.deviceid = XIAllMasterDevices;
    evmask.mask_len = sizeof(mask_bytes);
    evmask.mask = mask_bytes;
    XISelectEvents(display_, win, &evmask, 1);
  }
#endif

  if (role == SurfaceRole::kGuide && options_.steam_overlay_support) {
    // Declare overlay hidden before any map occurs.
    setSteamOverlay(entry->window, 0);
  } else if (role == SurfaceRole::kMain && options_.steam_game_id != 0) {
    const unsigned long game_id = options_.steam_game_id;
    XChangeProperty(display_, win, static_cast<Atom>(atom_steam_game_),
                    XA_CARDINAL, 32, PropModeReplace,
                    reinterpret_cast<const unsigned char*>(&game_id), 1);
  }

  EGLSurface egl_surf = eglCreateWindowSurface(
      asEglDisplay(egl_display_), asEglConfig(egl_config_),
      static_cast<EGLNativeWindowType>(win), nullptr);
  if (egl_surf == EGL_NO_SURFACE) {
    destroyView(*entry);
    return false;
  }
  entry->egl_surface = egl_surf;

  tracker_.registerView(id, role,
                        SurfaceSize{
                            .width = rect.width,
                            .height = rect.height,
                            .pixel_ratio = 1.0,
                        });
  tracker_.setConfigured(id, SurfaceSize{
                                 .width = rect.width,
                                 .height = rect.height,
                                 .pixel_ratio = 1.0,
                             });

  if (role == SurfaceRole::kMain) {
    XMapRaised(display_, win);
    entry->mapped = true;
  }

  XFlush(display_);
  views_.emplace(id, std::move(entry));
  return true;
}

void X11EglBackend::applyWindowHints(ViewEntry& entry,
                                     const MonitorRect& rect) {
  const Window win = static_cast<Window>(entry.window);

  XStoreName(display_, win, options_.title.c_str());

  XClassHint* class_hint = XAllocClassHint();
  if (class_hint != nullptr) {
    class_hint->res_name = const_cast<char*>(options_.app_class.c_str());
    class_hint->res_class = const_cast<char*>(options_.app_class.c_str());
    XSetClassHint(display_, win, class_hint);
    XFree(class_hint);
  }

  Atom delete_atom = static_cast<Atom>(atom_wm_delete_window_);
  XSetWMProtocols(display_, win, &delete_atom, 1);

  // Borderless window hints (matches gtk_window_set_decorated(..., FALSE)).
  MotifWmHints motif = {};
  motif.flags = kMwmHintsDecorations;
  motif.decorations = 0;
  XChangeProperty(display_, win, static_cast<Atom>(atom_motif_wm_hints_),
                  static_cast<Atom>(atom_motif_wm_hints_), 32, PropModeReplace,
                  reinterpret_cast<const unsigned char*>(&motif), 5);

  const Atom window_type = static_cast<Atom>(atom_net_wm_window_type_normal_);
  XChangeProperty(display_, win, static_cast<Atom>(atom_net_wm_window_type_),
                  XA_ATOM, 32, PropModeReplace,
                  reinterpret_cast<const unsigned char*>(&window_type), 1);

  const Atom fullscreen = static_cast<Atom>(atom_net_wm_state_fullscreen_);
  XChangeProperty(display_, win, static_cast<Atom>(atom_net_wm_state_), XA_ATOM,
                  32, PropModeReplace,
                  reinterpret_cast<const unsigned char*>(&fullscreen), 1);

  const unsigned long pid = static_cast<unsigned long>(getpid());
  XChangeProperty(display_, win, static_cast<Atom>(atom_net_wm_pid_),
                  XA_CARDINAL, 32, PropModeReplace,
                  reinterpret_cast<const unsigned char*>(&pid), 1);

  XMoveResizeWindow(display_, win, rect.x, rect.y,
                    static_cast<unsigned int>(rect.width),
                    static_cast<unsigned int>(rect.height));
}

void X11EglBackend::setSteamOverlay(unsigned long window, uint32_t value) {
  const unsigned long prop = value;
  XChangeProperty(display_, static_cast<Window>(window),
                  static_cast<Atom>(atom_steam_overlay_), XA_CARDINAL, 32,
                  PropModeReplace,
                  reinterpret_cast<const unsigned char*>(&prop), 1);
}

void X11EglBackend::setAcceptInput(unsigned long window, bool accept) {
  XWMHints* hints = XGetWMHints(display_, static_cast<Window>(window));
  XWMHints local_hints = {};
  XWMHints* target = hints != nullptr ? hints : &local_hints;
  target->flags |= InputHint;
  target->input = accept ? True : False;
  XSetWMHints(display_, static_cast<Window>(window), target);
  if (hints != nullptr) {
    XFree(hints);
  }
}

void X11EglBackend::fitViewToMonitor(ViewEntry& entry) {
  const MonitorRect rect = queryPrimaryMonitor();
  if (rect.width <= 0 || rect.height <= 0) {
    return;
  }
  const SurfaceSize prev = tracker_.size(entry.id);
  const SurfaceSize next{
      .width = rect.width,
      .height = rect.height,
      .pixel_ratio = prev.pixel_ratio > 0.0 ? prev.pixel_ratio : 1.0,
  };
  XMoveResizeWindow(display_, static_cast<Window>(entry.window), rect.x, rect.y,
                    static_cast<unsigned int>(rect.width),
                    static_cast<unsigned int>(rect.height));
  tracker_.setConfigured(entry.id, next);
  if (resize_handler_ && next != prev) {
    resize_handler_(entry.id, next);
  }
}

bool X11EglBackend::makeCurrent(ViewId id) {
  if (!initialized_) {
    return false;
  }
  const auto it = views_.find(id);
  if (it == views_.end() || it->second->egl_surface == nullptr) {
    return false;
  }
  EGLDisplay dpy = asEglDisplay(egl_display_);
  EGLSurface surf = asEglSurface(it->second->egl_surface);
  if (eglMakeCurrent(dpy, surf, surf, asEglContext(egl_context_)) != EGL_TRUE) {
    return false;
  }
  eglSwapInterval(dpy, 1);
  return true;
}

bool X11EglBackend::makeResourceCurrent() {
  if (!initialized_) {
    return false;
  }
  return eglMakeCurrent(asEglDisplay(egl_display_), EGL_NO_SURFACE,
                        EGL_NO_SURFACE,
                        asEglContext(egl_resource_context_)) == EGL_TRUE;
}

bool X11EglBackend::clearCurrent() {
  if (egl_display_ == nullptr) {
    return true;
  }
  return eglMakeCurrent(asEglDisplay(egl_display_), EGL_NO_SURFACE,
                        EGL_NO_SURFACE, EGL_NO_CONTEXT) == EGL_TRUE;
}

bool X11EglBackend::present(ViewId id) {
  if (!initialized_) {
    return false;
  }
  const auto it = views_.find(id);
  if (it == views_.end() || it->second->egl_surface == nullptr) {
    return false;
  }
  if (!tracker_.shouldPresent(id)) {
    return false;
  }
  if (eglSwapBuffers(asEglDisplay(egl_display_),
                     asEglSurface(it->second->egl_surface)) != EGL_TRUE) {
    return false;
  }
  tracker_.markFirstFrame(id);
  XFlush(display_);
  return true;
}

void X11EglBackend::setVisible(ViewId id, SurfaceMode mode) {
  const auto it = views_.find(id);
  if (it == views_.end()) {
    return;
  }
  ViewEntry& entry = *it->second;
  tracker_.setMode(id, mode);

  const Window win = static_cast<Window>(entry.window);
  if (mode == SurfaceMode::kHidden) {
    if (entry.role == SurfaceRole::kGuide && options_.steam_overlay_support) {
      setSteamOverlay(entry.window, 0);
    }
    if (entry.mapped) {
      XUnmapWindow(display_, win);
      entry.mapped = false;
    }
    XFlush(display_);
    return;
  }

  // Flag STEAM_OVERLAY before mapping so gamescope never treats it as a
  // regular window.
  if (entry.role == SurfaceRole::kGuide && options_.steam_overlay_support) {
    setSteamOverlay(entry.window, 1);
  }
  setAcceptInput(entry.window, mode == SurfaceMode::kInteractive);
  if (!entry.mapped) {
    XMapRaised(display_, win);
    entry.mapped = true;
  }
  XFlush(display_);
}

SurfaceSize X11EglBackend::size(ViewId id) const { return tracker_.size(id); }

bool X11EglBackend::aboveApplicationsOnly() const {
  return tracker_.aboveApplicationsOnly();
}

std::vector<int> X11EglBackend::pollFds() const {
  if (display_ == nullptr) {
    return {};
  }
  const int fd = ConnectionNumber(display_);
  if (fd < 0) {
    return {};
  }
  return {fd};
}

void X11EglBackend::dispatchEvents() {
  if (display_ == nullptr) {
    return;
  }

  while (XPending(display_) > 0) {
    XEvent ev = {};
    XNextEvent(display_, &ev);

#ifdef SWITCH_LAUNCHER_HAVE_XRANDR
    if (has_xrandr_ && ev.type == xrandr_event_base_ + RRScreenChangeNotify) {
      XRRUpdateConfiguration(&ev);
      for (auto& [id, entry] : views_) {
        (void)id;
        fitViewToMonitor(*entry);
      }
      continue;
    }
#endif

#ifdef SWITCH_LAUNCHER_HAVE_XI
    if (has_xi_ && ev.type == GenericEvent &&
        ev.xcookie.extension == xi_opcode_ &&
        XGetEventData(display_, &ev.xcookie)) {
      const auto* di = static_cast<const XIDeviceEvent*>(ev.xcookie.data);
      if (di != nullptr && pointer_handler_) {
        ViewEntry* entry =
            findByWindow(static_cast<unsigned long>(di->event));
        if (entry != nullptr) {
          const int64_t ts_us = static_cast<int64_t>(di->time) * 1000LL;
          std::vector<NormalizedPointerEvent> events;
          switch (ev.xcookie.evtype) {
            case XI_TouchBegin:
              events = input_router_.touchDown(entry->id, di->detail,
                                               di->event_x, di->event_y, ts_us);
              break;
            case XI_TouchUpdate:
              events = input_router_.touchMove(di->detail, di->event_x,
                                               di->event_y, ts_us);
              break;
            case XI_TouchEnd:
              events = input_router_.touchUp(di->detail, ts_us);
              break;
            default:
              break;
          }
          if (!events.empty()) {
            pointer_handler_(events);
          }
        }
      }
      XFreeEventData(display_, &ev.xcookie);
      continue;
    }
#endif

    switch (ev.type) {
      case ConfigureNotify: {
        ViewEntry* entry =
            findByWindow(static_cast<unsigned long>(ev.xconfigure.window));
        if (entry != nullptr && ev.xconfigure.width > 0 &&
            ev.xconfigure.height > 0) {
          const SurfaceSize prev = tracker_.size(entry->id);
          const SurfaceSize next{
              .width = ev.xconfigure.width,
              .height = ev.xconfigure.height,
              .pixel_ratio = prev.pixel_ratio > 0.0 ? prev.pixel_ratio : 1.0,
          };
          tracker_.setConfigured(entry->id, next);
          if (resize_handler_ && next != prev) {
            resize_handler_(entry->id, next);
          }
        }
        break;
      }
      case ClientMessage: {
        if (static_cast<Atom>(ev.xclient.message_type) ==
                static_cast<Atom>(atom_wm_protocols_) &&
            static_cast<Atom>(ev.xclient.data.l[0]) ==
                static_cast<Atom>(atom_wm_delete_window_)) {
          ViewEntry* entry =
              findByWindow(static_cast<unsigned long>(ev.xclient.window));
          if (entry != nullptr) {
            setVisible(entry->id, SurfaceMode::kHidden);
          }
        }
        break;
      }
      case EnterNotify: {
        ViewEntry* entry =
            findByWindow(static_cast<unsigned long>(ev.xcrossing.window));
        if (entry != nullptr && pointer_handler_) {
          const int64_t ts_us =
              static_cast<int64_t>(ev.xcrossing.time) * 1000LL;
          auto events = input_router_.pointerEnter(
              entry->id, static_cast<double>(ev.xcrossing.x),
              static_cast<double>(ev.xcrossing.y), ts_us);
          if (!events.empty()) {
            pointer_handler_(events);
          }
        }
        break;
      }
      case LeaveNotify: {
        if (pointer_handler_) {
          const int64_t ts_us =
              static_cast<int64_t>(ev.xcrossing.time) * 1000LL;
          auto events = input_router_.pointerLeave(ts_us);
          if (!events.empty()) {
            pointer_handler_(events);
          }
        }
        break;
      }
      case MotionNotify: {
        ViewEntry* entry =
            findByWindow(static_cast<unsigned long>(ev.xmotion.window));
        if (entry != nullptr && pointer_handler_) {
          const int64_t ts_us =
              static_cast<int64_t>(ev.xmotion.time) * 1000LL;
          auto events = input_router_.pointerMotion(
              entry->id, static_cast<double>(ev.xmotion.x),
              static_cast<double>(ev.xmotion.y), ts_us);
          if (!events.empty()) {
            pointer_handler_(events);
          }
        }
        break;
      }
      case ButtonPress:
      case ButtonRelease: {
        ViewEntry* entry =
            findByWindow(static_cast<unsigned long>(ev.xbutton.window));
        int64_t button = 0;
        switch (ev.xbutton.button) {
          case Button1:
            button = kPointerButtonPrimary;
            break;
          case Button2:
            button = kPointerButtonMiddle;
            break;
          case Button3:
            button = kPointerButtonSecondary;
            break;
          default:
            break;
        }
        if (entry != nullptr && button != 0 && pointer_handler_) {
          const int64_t ts_us =
              static_cast<int64_t>(ev.xbutton.time) * 1000LL;
          auto events = input_router_.pointerButton(
              entry->id, button, ev.type == ButtonPress,
              static_cast<double>(ev.xbutton.x),
              static_cast<double>(ev.xbutton.y), ts_us);
          if (!events.empty()) {
            pointer_handler_(events);
          }
        }
        break;
      }
      default:
        break;
    }
  }
}

void* X11EglBackend::resolveGlProc(const char* name) const {
  if (name == nullptr) {
    return nullptr;
  }
  return reinterpret_cast<void*>(eglGetProcAddress(name));
}

X11EglBackend::ViewEntry* X11EglBackend::findByWindow(unsigned long window) {
  for (auto& [id, entry] : views_) {
    (void)id;
    if (entry->window == window) {
      return entry.get();
    }
  }
  return nullptr;
}

void X11EglBackend::destroyView(ViewEntry& entry) {
  if (entry.egl_surface != nullptr && egl_display_ != nullptr) {
    eglDestroySurface(asEglDisplay(egl_display_),
                      asEglSurface(entry.egl_surface));
    entry.egl_surface = nullptr;
  }
  if (entry.window != 0 && display_ != nullptr) {
    XDestroyWindow(display_, static_cast<Window>(entry.window));
    entry.window = 0;
  }
  if (entry.colormap != 0 && display_ != nullptr) {
    XFreeColormap(display_, static_cast<Colormap>(entry.colormap));
    entry.colormap = 0;
  }
}

void X11EglBackend::shutdown() {
  if (egl_display_ != nullptr) {
    clearCurrent();
  }

  for (auto& [id, entry] : views_) {
    (void)id;
    destroyView(*entry);
  }
  views_.clear();

  if (egl_display_ != nullptr) {
    EGLDisplay dpy = asEglDisplay(egl_display_);
    if (egl_resource_context_ != nullptr) {
      eglDestroyContext(dpy, asEglContext(egl_resource_context_));
      egl_resource_context_ = nullptr;
    }
    if (egl_context_ != nullptr) {
      eglDestroyContext(dpy, asEglContext(egl_context_));
      egl_context_ = nullptr;
    }
    eglTerminate(dpy);
    egl_display_ = nullptr;
  }
  egl_config_ = nullptr;

  if (display_ != nullptr) {
    XCloseDisplay(display_);
    display_ = nullptr;
  }
  initialized_ = false;
}

}  // namespace switch_launcher::embedder
