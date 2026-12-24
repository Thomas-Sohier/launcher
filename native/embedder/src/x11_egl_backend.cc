#include "x11_egl_backend.h"

#include "event_loop.h"
#include "frame_pacer.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <X11/XKBlib.h>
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
#include <iostream>

namespace switch_launcher::embedder {
namespace {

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
    : options_(std::move(options)) {}

X11EglBackend::~X11EglBackend() { shutdown(); }

bool X11EglBackend::initialize() {
  if (egl_ != nullptr) {
    return true;
  }

  // The platform and raster threads both use this display.
  static const bool threads_ready = XInitThreads() != 0;
  if (!threads_ready) {
    return false;
  }
  const char* dpy_name =
      options_.display_name.empty() ? nullptr : options_.display_name.c_str();
  display_ = XOpenDisplay(dpy_name);
  if (display_ == nullptr) {
    return false;
  }

  watchConnection();
  screen_ = DefaultScreen(display_);
  root_window_ = static_cast<unsigned long>(RootWindow(display_, screen_));
  internAtoms();
  // An auto-repeat is then a press without release, not a release and a press.
  XkbSetDetectableAutoRepeat(display_, True, nullptr);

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
  refresh_hz_ = queryPrimaryMonitor().refresh_hz;
  return true;
}

// Xlib calls exit() on a lost connection, which would skip the app's cleanup.
// With an exit handler that returns (libX11 1.7), the display is only marked
// broken and every later call on it does nothing.
void X11EglBackend::watchConnection() {
  XSetIOErrorHandler([](Display*) { return 0; });
  XSetIOErrorExitHandler(
      display_,
      [](Display*, void* self) {
        auto expected = Connection::kAlive;
        static_cast<X11EglBackend*>(self)->connection_.compare_exchange_strong(
            expected, Connection::kBroken);
      },
      this);
}

void X11EglBackend::reportLoss() {
  auto expected = Connection::kBroken;
  if (!connection_.compare_exchange_strong(expected, Connection::kReported)) {
    return;
  }
  std::cerr << "[embedder] X server connection broken\n";
  if (stop_handler_) {
    stop_handler_(StopReason::kDisplayLost);
  }
}

bool X11EglBackend::initEgl() {
  const auto pick = [this](void* dpy, std::span<void* const> configs) -> void* {
    // Prefer a 32-bit ARGB X11 visual so STEAM_OVERLAY composites with alpha.
    void* chosen_cfg = nullptr;
    EGLint chosen_visual_id = 0;
    for (void* config : configs) {
      EGLint vid = 0;
      if (eglGetConfigAttrib(dpy, config, EGL_NATIVE_VISUAL_ID, &vid) !=
              EGL_TRUE ||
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
        chosen_cfg = config;
        chosen_visual_id = vid;
      }
      if (depth == 32) {
        chosen_cfg = config;
        chosen_visual_id = vid;
        break;
      }
    }
    native_visual_id_ = chosen_visual_id;
    return chosen_visual_id != 0 ? chosen_cfg : nullptr;
  };
  egl_ = EglSession::create(EGL_PLATFORM_X11_KHR, display_, pick);
  return egl_ != nullptr;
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
          for (int i = 0; i < res->nmode; ++i) {
            const XRRModeInfo& mode = res->modes[i];
            if (mode.id == crtc->mode) {
              rect.refresh_hz = modeRefreshRate(
                  mode.dotClock, mode.hTotal, mode.vTotal,
                  (mode.modeFlags & RR_Interlace) != 0,
                  (mode.modeFlags & RR_DoubleScan) != 0);
            }
          }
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
  if (egl_ == nullptr || views_.state(id)) {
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
  swa.event_mask = StructureNotifyMask | ExposureMask | FocusChangeMask |
                   KeyPressMask | KeyReleaseMask | ButtonPressMask |
                   ButtonReleaseMask | PointerMotionMask | EnterWindowMask |
                   LeaveWindowMask;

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

  Surface surface{
      .role = role,
      .window = static_cast<unsigned long>(win),
      .colormap = static_cast<unsigned long>(colormap),
  };

  applyWindowHints(surface.window, rect);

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
    setSteamOverlay(surface.window, 0);
  } else if (role == SurfaceRole::kMain && options_.steam_game_id != 0) {
    const unsigned long game_id = options_.steam_game_id;
    XChangeProperty(display_, win, static_cast<Atom>(atom_steam_game_),
                    XA_CARDINAL, 32, PropModeReplace,
                    reinterpret_cast<const unsigned char*>(&game_id), 1);
  }

  surface.egl_surface =
      egl_->createWindowSurface(static_cast<std::uintptr_t>(win));
  if (surface.egl_surface == nullptr) {
    destroyView(surface);
    return false;
  }

  if (role == SurfaceRole::kMain) {
    XMapRaised(display_, win);
  }
  XFlush(display_);

  const std::lock_guard<std::mutex> lock(views_.mutex);
  views_.views.emplace(
      id, Views::View{
              .state = {.mode = role == SurfaceRole::kMain
                                    ? SurfaceMode::kInteractive
                                    : SurfaceMode::kHidden,
                        .handshake = Handshake::kConfigured,
                        .size = {.width = rect.width, .height = rect.height}},
              .surface = surface,
          });
  return true;
}

void X11EglBackend::applyWindowHints(unsigned long window,
                                     const MonitorRect& rect) {
  const Window win = static_cast<Window>(window);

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

void X11EglBackend::fitViewToMonitor(ViewId id) {
  const MonitorRect rect = queryPrimaryMonitor();
  if (rect.width <= 0 || rect.height <= 0) {
    return;
  }
  unsigned long window = 0;
  {
    const std::lock_guard<std::mutex> lock(views_.mutex);
    const Views::View* view = views_.find(id);
    if (view == nullptr) {
      return;
    }
    window = view->surface.window;
  }
  XMoveResizeWindow(display_, static_cast<Window>(window), rect.x, rect.y,
                    static_cast<unsigned int>(rect.width),
                    static_cast<unsigned int>(rect.height));
  resizeView(id, {.width = rect.width,
                  .height = rect.height,
                  .pixel_ratio = 0.0});
}

void X11EglBackend::resizeView(ViewId id, SurfaceSize size) {
  {
    const std::lock_guard<std::mutex> lock(views_.mutex);
    Views::View* view = views_.find(id);
    if (view == nullptr || !view->state.resize(size)) {
      return;
    }
  }
  if (view_changed_) {
    view_changed_(id);
  }
}

std::optional<ViewState> X11EglBackend::view(ViewId id) const {
  return views_.state(id);
}

bool X11EglBackend::makeCurrent() {
  if (egl_ == nullptr) {
    return false;
  }
  const std::lock_guard<std::mutex> lock(views_.mutex);
  const Views::View* main = views_.find(kMainViewId);
  // Interval 0: with 1, a window that is covered makes eglSwapBuffers block the
  // raster thread for a second under Xwayland. The vsync timer paces.
  return main != nullptr && egl_->makeCurrent(main->surface.egl_surface, 0);
}

bool X11EglBackend::makeResourceCurrent() {
  return egl_ != nullptr && egl_->makeResourceCurrent();
}

bool X11EglBackend::clearCurrent() {
  return egl_ == nullptr || egl_->clearCurrent();
}

bool X11EglBackend::presentFrame(ViewId id, const std::function<void()>& draw) {
  if (egl_ == nullptr) {
    return false;
  }
  void* egl_surface = nullptr;
  {
    const std::lock_guard<std::mutex> lock(views_.mutex);
    const Views::View* view = views_.find(id);
    if (view == nullptr || !view->state.isPresentable()) {
      return true;
    }
    egl_surface = view->surface.egl_surface;
  }
  if (!egl_->makeCurrent(egl_surface, 0)) {
    return false;
  }
  if (draw) {
    draw();
  }
  if (!egl_->swapBuffers(egl_surface)) {
    return false;
  }
  XFlush(display_);
  return true;
}

void X11EglBackend::setVisible(ViewId id, SurfaceMode mode) {
  const std::lock_guard<std::mutex> lock(views_.mutex);
  Views::View* view = views_.find(id);
  if (view == nullptr) {
    return;
  }
  // The window is mapped exactly while the view is visible.
  const bool was_visible = view->state.isVisible();
  view->state.mode = mode;

  const Surface& surface = view->surface;
  const Window win = static_cast<Window>(surface.window);
  const bool overlay =
      surface.role == SurfaceRole::kGuide && options_.steam_overlay_support;
  if (mode == SurfaceMode::kHidden) {
    if (overlay) {
      setSteamOverlay(surface.window, 0);
    }
    if (was_visible) {
      XUnmapWindow(display_, win);
      // No gesture outlives its window. The handler takes no lock of ours.
      const auto events = input_router_.cancelView(
          id, static_cast<int64_t>(EventLoop::monotonicNowNs() / 1000));
      if (!events.empty() && pointer_handler_) {
        pointer_handler_(events);
      }
    }
    XFlush(display_);
    return;
  }

  // Flag STEAM_OVERLAY before mapping so gamescope never treats it as a
  // regular window.
  if (overlay) {
    setSteamOverlay(surface.window, 1);
  }
  setAcceptInput(surface.window, mode == SurfaceMode::kInteractive);
  if (!was_visible) {
    XMapRaised(display_, win);
  }
  XFlush(display_);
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

// Any Xlib exchange, on either thread, may read the connection and queue
// events: the fd then stays silent. So the queue is emptied before each wait
// too. What the raster thread queues during the wait itself is still only seen
// at the next wake-up.
void X11EglBackend::prepareEvents() { drainEvents(); }

void X11EglBackend::dispatchEvents(bool readable) {
  if (readable) {
    drainEvents();
  }
}

void X11EglBackend::drainEvents() {
  if (display_ == nullptr) {
    return;
  }

  // Also flushes our requests, and never blocks.
  while (XEventsQueued(display_, QueuedAfterFlush) > 0) {
    XEvent ev = {};
    XNextEvent(display_, &ev);

#ifdef SWITCH_LAUNCHER_HAVE_XRANDR
    if (has_xrandr_ && ev.type == xrandr_event_base_ + RRScreenChangeNotify) {
      XRRUpdateConfiguration(&ev);
      // Only this thread adds views: the keys may be read unlocked.
      for (const auto& [id, view] : views_.views) {
        fitViewToMonitor(id);
      }
      refresh_hz_ = queryPrimaryMonitor().refresh_hz;
      if (display_changed_) {
        display_changed_();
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
        const auto id = findByWindow(static_cast<unsigned long>(di->event));
        if (id) {
          const int64_t ts_us = static_cast<int64_t>(di->time) * 1000LL;
          std::vector<NormalizedPointerEvent> events;
          switch (ev.xcookie.evtype) {
            case XI_TouchBegin:
              events = input_router_.touchDown(*id, di->detail,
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
        const auto id =
            findByWindow(static_cast<unsigned long>(ev.xconfigure.window));
        if (id) {
          resizeView(*id, {.width = ev.xconfigure.width,
                           .height = ev.xconfigure.height,
                           .pixel_ratio = 0.0});
        }
        break;
      }
      case ClientMessage: {
        if (static_cast<Atom>(ev.xclient.message_type) ==
                static_cast<Atom>(atom_wm_protocols_) &&
            static_cast<Atom>(ev.xclient.data.l[0]) ==
                static_cast<Atom>(atom_wm_delete_window_)) {
          const auto id =
              findByWindow(static_cast<unsigned long>(ev.xclient.window));
          if (id == kMainViewId) {
            // The window stays up while the app cleans up.
            if (stop_handler_) {
              stop_handler_(StopReason::kWindowClosed);
            }
          } else if (id) {
            setVisible(*id, SurfaceMode::kHidden);
          }
        }
        break;
      }
      case KeyPress:
      case KeyRelease: {
        KeySym keysym = NoSymbol;
        char text[8];
        // Applies the layout and its levels; the character is derived later.
        XLookupString(&ev.xkey, text, sizeof(text), &keysym, nullptr);
        // X keycodes are evdev codes shifted by 8.
        const uint32_t evdev = ev.xkey.keycode - 8;
        const uint32_t modifiers = gdkModifiers(ev.xkey.state);
        if (ev.type == KeyPress) {
          sendKeyboard(PressedKey{
              .evdev = evdev,
              .keysym = static_cast<uint32_t>(keysym),
              .modifiers = modifiers,
              .repeat = std::nullopt});
        } else {
          sendKeyboard(ReleasedKey{
              .evdev = evdev, .modifiers = modifiers});
        }
        break;
      }
      case FocusIn:
      case FocusOut: {
        // NotifyPointer only says that the pointer is over us.
        if (ev.xfocus.detail == NotifyPointer) {
          break;
        }
        const auto id =
            findByWindow(static_cast<unsigned long>(ev.xfocus.window));
        if (id) {
          sendKeyboard(KeyboardFocus{
              .view = ev.type == FocusIn ? id : std::nullopt});
        }
        break;
      }
      case MappingNotify:
        XRefreshKeyboardMapping(&ev.xmapping);
        break;
      case EnterNotify: {
        const auto id =
            findByWindow(static_cast<unsigned long>(ev.xcrossing.window));
        if (id && pointer_handler_) {
          const int64_t ts_us =
              static_cast<int64_t>(ev.xcrossing.time) * 1000LL;
          auto events = input_router_.pointerEnter(
              *id, static_cast<double>(ev.xcrossing.x),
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
        const auto id =
            findByWindow(static_cast<unsigned long>(ev.xmotion.window));
        if (id && pointer_handler_) {
          const int64_t ts_us =
              static_cast<int64_t>(ev.xmotion.time) * 1000LL;
          auto events = input_router_.pointerMotion(
              *id, static_cast<double>(ev.xmotion.x),
              static_cast<double>(ev.xmotion.y), ts_us);
          if (!events.empty()) {
            pointer_handler_(events);
          }
        }
        break;
      }
      case ButtonPress:
      case ButtonRelease: {
        const auto id =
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
        // Buttons 4 to 7 are wheel steps: 53 px each, as GTK did.
        constexpr double kWheelStep = 53.0;
        if (id && ev.type == ButtonPress && ev.xbutton.button >= 4 &&
            ev.xbutton.button <= 7 && pointer_handler_) {
          const int64_t ts_us =
              static_cast<int64_t>(ev.xbutton.time) * 1000LL;
          const double step =
              ev.xbutton.button % 2 == 0 ? -kWheelStep : kWheelStep;
          const bool vertical = ev.xbutton.button <= 5;
          auto events = input_router_.pointerMotion(
              *id, static_cast<double>(ev.xbutton.x),
              static_cast<double>(ev.xbutton.y), ts_us);
          const auto scroll = input_router_.pointerScroll(
              vertical ? 0.0 : step, vertical ? step : 0.0, ts_us);
          events.insert(events.end(), scroll.begin(), scroll.end());
          pointer_handler_(events);
        }
        if (id && button != 0 && pointer_handler_) {
          const int64_t ts_us =
              static_cast<int64_t>(ev.xbutton.time) * 1000LL;
          auto events = input_router_.pointerButton(
              *id, button, ev.type == ButtonPress,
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
  reportLoss();
}

void X11EglBackend::sendKeyboard(const KeyboardInput& input) {
  if (keyboard_handler_) {
    keyboard_handler_(input);
  }
}

void* X11EglBackend::resolveGlProc(const char* name) const {
  return EglSession::resolveGlProc(name);
}

std::optional<ViewId> X11EglBackend::findByWindow(unsigned long window) const {
  const std::lock_guard<std::mutex> lock(views_.mutex);
  for (const auto& [id, view] : views_.views) {
    if (view.surface.window == window) {
      return id;
    }
  }
  return std::nullopt;
}

void X11EglBackend::destroyView(Surface& surface) {
  if (surface.egl_surface != nullptr && egl_ != nullptr) {
    egl_->destroySurface(surface.egl_surface);
    surface.egl_surface = nullptr;
  }
  if (surface.window != 0 && display_ != nullptr) {
    XDestroyWindow(display_, static_cast<Window>(surface.window));
    surface.window = 0;
  }
  if (surface.colormap != 0 && display_ != nullptr) {
    XFreeColormap(display_, static_cast<Colormap>(surface.colormap));
    surface.colormap = 0;
  }
}

void X11EglBackend::shutdown() {
  clearCurrent();

  {
    const std::lock_guard<std::mutex> lock(views_.mutex);
    for (auto& [id, view] : views_.views) {
      destroyView(view.surface);
    }
    views_.views.clear();
  }

  egl_.reset();

  if (display_ != nullptr) {
    XCloseDisplay(display_);
    display_ = nullptr;
  }
}

}  // namespace switch_launcher::embedder
