#include "wayland_backend.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <poll.h>
#include <wayland-client.h>
#include <wayland-egl.h>

#include <algorithm>
#include <cerrno>
#include <cstring>
#include <iostream>

#include "xdg-shell-client-protocol.h"
// wlr-layer-shell-unstable-v1 uses `namespace` as a C parameter name.
#define namespace layer_namespace
#include "wlr-layer-shell-unstable-v1-client-protocol.h"
#undef namespace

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

EGLDisplay getWaylandEglDisplay(wl_display* display) noexcept {
  if (auto* fn = reinterpret_cast<EglGetPlatformDisplayFn>(
          eglGetProcAddress("eglGetPlatformDisplay"));
      fn != nullptr) {
    EGLDisplay dpy = fn(EGL_PLATFORM_WAYLAND_KHR, display, nullptr);
    if (dpy != EGL_NO_DISPLAY) {
      return dpy;
    }
  }
  if (auto* fn = reinterpret_cast<EglGetPlatformDisplayExtFn>(
          eglGetProcAddress("eglGetPlatformDisplayEXT"));
      fn != nullptr) {
    EGLDisplay dpy = fn(EGL_PLATFORM_WAYLAND_KHR, display, nullptr);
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

constexpr uint32_t kAllEdgesAnchor =
    ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP | ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT |
    ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM | ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT;

}  // namespace

WaylandBackend::WaylandBackend(WaylandBackendOptions options)
    : options_(std::move(options)),
      tracker_(options_.above_applications_only) {}

WaylandBackend::~WaylandBackend() { shutdown(); }

bool WaylandBackend::initialize() {
  if (initialized_) {
    return true;
  }

  const char* socket =
      options_.socket_name.empty() ? nullptr : options_.socket_name.c_str();
  display_ = wl_display_connect(socket);
  if (display_ == nullptr) {
    return false;
  }

  registry_ = wl_display_get_registry(display_);
  if (registry_ == nullptr) {
    shutdown();
    return false;
  }

  static constexpr wl_registry_listener kRegistryListener = {
      .global = &WaylandBackend::onRegistryGlobal,
      .global_remove = &WaylandBackend::onRegistryGlobalRemove,
  };
  wl_registry_add_listener(registry_, &kRegistryListener, this);

  if (wl_display_roundtrip(display_) < 0 || compositor_ == nullptr) {
    shutdown();
    return false;
  }

  // Second roundtrip collects initial output properties (e.g. scale).
  if (output_ != nullptr) {
    wl_display_roundtrip(display_);
  }

  if (!initEgl()) {
    shutdown();
    return false;
  }

  initialized_ = true;
  return true;
}

bool WaylandBackend::initEgl() {
  EGLDisplay dpy = getWaylandEglDisplay(display_);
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

  EGLConfig cfg = nullptr;
  EGLint num_configs = 0;
  if (eglChooseConfig(dpy, kConfigAttribs, &cfg, 1, &num_configs) != EGL_TRUE ||
      num_configs < 1 || cfg == nullptr) {
    return false;
  }
  egl_config_ = cfg;

  EGLContext ctx = createEsContext(dpy, cfg, EGL_NO_CONTEXT);
  if (ctx == EGL_NO_CONTEXT) {
    return false;
  }
  egl_context_ = ctx;

  EGLContext res_ctx = createEsContext(dpy, cfg, ctx);
  if (res_ctx == EGL_NO_CONTEXT) {
    return false;
  }
  egl_resource_context_ = res_ctx;
  return true;
}

bool WaylandBackend::createView(ViewId id, SurfaceRole role) {
  if (!initialized_ || views_.contains(id)) {
    return false;
  }
  if (role == SurfaceRole::kMain && xdg_wm_base_ == nullptr) {
    return false;
  }
  if (role == SurfaceRole::kGuide && layer_shell_ == nullptr) {
    return false;
  }

  auto entry = std::make_unique<ViewEntry>();
  entry->id = id;
  entry->role = role;
  entry->scale = std::max(1, output_scale_);
  entry->owner = this;

  entry->surface = wl_compositor_create_surface(compositor_);
  if (entry->surface == nullptr) {
    return false;
  }

  const int initial_w = std::max(1, options_.default_width);
  const int initial_h = std::max(1, options_.default_height);
  tracker_.registerView(
      id, role,
      SurfaceSize{
          .width = initial_w,
          .height = initial_h,
          .pixel_ratio = static_cast<double>(entry->scale),
      });

  if (role == SurfaceRole::kMain) {
    entry->xdg_surf =
        xdg_wm_base_get_xdg_surface(xdg_wm_base_, entry->surface);
    if (entry->xdg_surf == nullptr) {
      destroyView(*entry);
      tracker_.removeView(id);
      return false;
    }

    static constexpr xdg_surface_listener kXdgSurfaceListener = {
        .configure = &WaylandBackend::onXdgSurfaceConfigure,
    };
    xdg_surface_add_listener(entry->xdg_surf, &kXdgSurfaceListener,
                             entry.get());

    entry->toplevel = xdg_surface_get_toplevel(entry->xdg_surf);
    if (entry->toplevel == nullptr) {
      destroyView(*entry);
      tracker_.removeView(id);
      return false;
    }

    static constexpr xdg_toplevel_listener kToplevelListener = {
        .configure = &WaylandBackend::onXdgToplevelConfigure,
        .close = &WaylandBackend::onXdgToplevelClose,
        .configure_bounds = nullptr,
        .wm_capabilities = nullptr,
    };
    xdg_toplevel_add_listener(entry->toplevel, &kToplevelListener, entry.get());
    xdg_toplevel_set_app_id(entry->toplevel, options_.app_id.c_str());
    xdg_toplevel_set_title(entry->toplevel, options_.title.c_str());
    xdg_toplevel_set_fullscreen(entry->toplevel, nullptr);
  } else {
    entry->layer_surface = zwlr_layer_shell_v1_get_layer_surface(
        layer_shell_, entry->surface, output_,
        ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY, options_.guide_namespace.c_str());
    if (entry->layer_surface == nullptr) {
      destroyView(*entry);
      tracker_.removeView(id);
      return false;
    }

    static constexpr zwlr_layer_surface_v1_listener kLayerListener = {
        .configure = &WaylandBackend::onLayerSurfaceConfigure,
        .closed = &WaylandBackend::onLayerSurfaceClosed,
    };
    zwlr_layer_surface_v1_add_listener(entry->layer_surface, &kLayerListener,
                                       entry.get());
    zwlr_layer_surface_v1_set_anchor(entry->layer_surface, kAllEdgesAnchor);
    zwlr_layer_surface_v1_set_size(entry->layer_surface, 0, 0);
    zwlr_layer_surface_v1_set_exclusive_zone(entry->layer_surface, 0);
    zwlr_layer_surface_v1_set_keyboard_interactivity(
        entry->layer_surface, ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE);
    // Start passive and unmapped with an empty input region until explicitly
    // shown.
    applyInputRegion(*entry, true);
  }

  wl_surface_set_buffer_scale(entry->surface, entry->scale);
  // Mandatory initial empty commit (no buffer attached) before configure.
  wl_surface_commit(entry->surface);
  waitForConfigure(*entry, 150);

  if (!entry->configured) {
    std::cerr << "[embedder] wayland view " << id
              << " not yet configured after initial commit\n";
  }

  const SurfaceSize sz = tracker_.size(id);
  const int phys_w = std::max(1, sz.isValid() ? sz.physicalWidth() : initial_w * entry->scale);
  const int phys_h = std::max(1, sz.isValid() ? sz.physicalHeight() : initial_h * entry->scale);

  entry->egl_window = wl_egl_window_create(entry->surface, phys_w, phys_h);
  if (entry->egl_window == nullptr) {
    destroyView(*entry);
    tracker_.removeView(id);
    return false;
  }

  EGLSurface egl_surf = eglCreateWindowSurface(
      asEglDisplay(egl_display_), asEglConfig(egl_config_),
      reinterpret_cast<EGLNativeWindowType>(entry->egl_window), nullptr);
  if (egl_surf == EGL_NO_SURFACE) {
    destroyView(*entry);
    tracker_.removeView(id);
    return false;
  }
  entry->egl_surface = egl_surf;

  views_.emplace(id, std::move(entry));
  return true;
}

bool WaylandBackend::makeCurrent(ViewId id) {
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
  // Frame pacing on Wayland is driven by wl_surface_frame / scheduler so
  // eglSwapBuffers never stalls on unmapped surfaces.
  eglSwapInterval(dpy, 0);
  return true;
}

bool WaylandBackend::makeResourceCurrent() {
  if (!initialized_) {
    return false;
  }
  return eglMakeCurrent(asEglDisplay(egl_display_), EGL_NO_SURFACE,
                        EGL_NO_SURFACE,
                        asEglContext(egl_resource_context_)) == EGL_TRUE;
}

bool WaylandBackend::clearCurrent() {
  if (egl_display_ == nullptr) {
    return true;
  }
  return eglMakeCurrent(asEglDisplay(egl_display_), EGL_NO_SURFACE,
                        EGL_NO_SURFACE, EGL_NO_CONTEXT) == EGL_TRUE;
}

bool WaylandBackend::present(ViewId id) {
  if (!initialized_) {
    return false;
  }
  const auto it = views_.find(id);
  if (it == views_.end() || it->second->egl_surface == nullptr ||
      it->second->closed) {
    return false;
  }
  if (!tracker_.shouldPresent(id)) {
    return false;
  }

  ViewEntry& entry = *it->second;
  if (!entry.configured) {
    return false;
  }
  wl_surface_set_buffer_scale(entry.surface, entry.scale);
  if (eglSwapBuffers(asEglDisplay(egl_display_),
                     asEglSurface(entry.egl_surface)) != EGL_TRUE) {
    return false;
  }
  tracker_.markFirstFrame(id);
  wl_display_flush(display_);
  return true;
}

void WaylandBackend::setVisible(ViewId id, SurfaceMode mode) {
  const auto it = views_.find(id);
  if (it == views_.end()) {
    return;
  }
  ViewEntry& entry = *it->second;

  if (entry.surface == nullptr || entry.closed) {
    tracker_.setMode(id, mode);
    return;
  }

  if (mode == SurfaceMode::kHidden) {
    tracker_.setMode(id, mode);
    if (entry.role == SurfaceRole::kGuide && entry.layer_surface != nullptr) {
      applyLayerInteractivity(entry, mode);
    }
    applyInputRegion(entry, true);
    unmapSurface(entry);
    return;
  }

  if (entry.role == SurfaceRole::kGuide && entry.layer_surface != nullptr) {
    applyLayerInteractivity(entry, mode);
  }
  applyInputRegion(entry, mode == SurfaceMode::kNotice);
  wl_surface_commit(entry.surface);
  if (!entry.configured) {
    waitForConfigure(entry, 150);
  } else {
    wl_display_flush(display_);
  }
  tracker_.setMode(id, mode);
}

SurfaceSize WaylandBackend::size(ViewId id) const { return tracker_.size(id); }

bool WaylandBackend::aboveApplicationsOnly() const {
  return tracker_.aboveApplicationsOnly();
}

std::vector<int> WaylandBackend::pollFds() const {
  if (display_ == nullptr) {
    return {};
  }
  const int fd = wl_display_get_fd(display_);
  if (fd < 0) {
    return {};
  }
  return {fd};
}

void WaylandBackend::dispatchEvents() {
  if (display_ == nullptr) {
    return;
  }

  while (wl_display_prepare_read(display_) != 0) {
    wl_display_dispatch_pending(display_);
  }
  wl_display_flush(display_);

  struct pollfd pfd = {};
  pfd.fd = wl_display_get_fd(display_);
  pfd.events = POLLIN;
  const int rc = ::poll(&pfd, 1, 0);
  if (rc > 0 && (pfd.revents & POLLIN) != 0) {
    wl_display_read_events(display_);
    wl_display_dispatch_pending(display_);
  } else {
    wl_display_cancel_read(display_);
  }
}

void* WaylandBackend::resolveGlProc(const char* name) const {
  if (name == nullptr) {
    return nullptr;
  }
  return reinterpret_cast<void*>(eglGetProcAddress(name));
}

void WaylandBackend::applyLayerInteractivity(ViewEntry& entry,
                                             SurfaceMode mode) {
  const uint32_t interactivity =
      mode == SurfaceMode::kInteractive
          ? ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_EXCLUSIVE
          : ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE;
  zwlr_layer_surface_v1_set_keyboard_interactivity(entry.layer_surface,
                                                   interactivity);
}

void WaylandBackend::applyInputRegion(ViewEntry& entry, bool empty) {
  if (empty) {
    wl_region* region = wl_compositor_create_region(compositor_);
    wl_surface_set_input_region(entry.surface, region);
    wl_region_destroy(region);
  } else {
    wl_surface_set_input_region(entry.surface, nullptr);
  }
}

void WaylandBackend::unmapSurface(ViewEntry& entry) {
  wl_surface_attach(entry.surface, nullptr, 0, 0);
  wl_surface_commit(entry.surface);
  wl_display_flush(display_);
  entry.configured = false;
}

bool WaylandBackend::waitForConfigure(ViewEntry& entry, int timeout_ms) {
  if (entry.configured) {
    return true;
  }
  if (wl_display_roundtrip(display_) < 0) {
    return false;
  }
  if (entry.configured) {
    return true;
  }
  const int fd = wl_display_get_fd(display_);
  if (fd < 0) {
    return entry.configured;
  }
  int remaining_ms = timeout_ms;
  constexpr int kStepMs = 5;
  while (!entry.configured && remaining_ms > 0) {
    while (wl_display_prepare_read(display_) != 0) {
      wl_display_dispatch_pending(display_);
    }
    wl_display_flush(display_);
    struct pollfd pfd = {};
    pfd.fd = fd;
    pfd.events = POLLIN;
    const int rc = ::poll(&pfd, 1, std::min(kStepMs, remaining_ms));
    if (rc > 0 && (pfd.revents & POLLIN) != 0) {
      wl_display_read_events(display_);
      wl_display_dispatch_pending(display_);
    } else {
      wl_display_cancel_read(display_);
    }
    remaining_ms -= kStepMs;
  }
  return entry.configured;
}

void WaylandBackend::handleConfigure(ViewEntry& entry,
                                     uint32_t width,
                                     uint32_t height) {
  entry.configured = true;
  SurfaceSize new_size;
  if (width > 0 && height > 0) {
    new_size = SurfaceSize{
        .width = static_cast<int>(width),
        .height = static_cast<int>(height),
        .pixel_ratio = static_cast<double>(entry.scale),
    };
  }
  tracker_.setConfigured(entry.id, new_size);

  if (width > 0 && height > 0) {
    resizeEglWindow(entry, static_cast<int>(width), static_cast<int>(height));
  }
}

void WaylandBackend::resizeEglWindow(ViewEntry& entry,
                                     int logical_w,
                                     int logical_h) {
  if (entry.egl_window == nullptr) {
    return;
  }
  const int phys_w = std::max(1, logical_w * entry.scale);
  const int phys_h = std::max(1, logical_h * entry.scale);
  wl_egl_window_resize(entry.egl_window, phys_w, phys_h, 0, 0);
}

void WaylandBackend::destroyView(ViewEntry& entry) {
  if (entry.egl_surface != nullptr && egl_display_ != nullptr) {
    eglDestroySurface(asEglDisplay(egl_display_),
                      asEglSurface(entry.egl_surface));
    entry.egl_surface = nullptr;
  }
  if (entry.egl_window != nullptr) {
    wl_egl_window_destroy(entry.egl_window);
    entry.egl_window = nullptr;
  }
  if (entry.layer_surface != nullptr) {
    zwlr_layer_surface_v1_destroy(entry.layer_surface);
    entry.layer_surface = nullptr;
  }
  if (entry.toplevel != nullptr) {
    xdg_toplevel_destroy(entry.toplevel);
    entry.toplevel = nullptr;
  }
  if (entry.xdg_surf != nullptr) {
    xdg_surface_destroy(entry.xdg_surf);
    entry.xdg_surf = nullptr;
  }
  if (entry.surface != nullptr) {
    wl_surface_destroy(entry.surface);
    entry.surface = nullptr;
  }
}

void WaylandBackend::shutdown() {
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

  if (layer_shell_ != nullptr) {
    if (zwlr_layer_shell_v1_get_version(layer_shell_) >=
        ZWLR_LAYER_SHELL_V1_DESTROY_SINCE_VERSION) {
      zwlr_layer_shell_v1_destroy(layer_shell_);
    }
    layer_shell_ = nullptr;
  }
  if (xdg_wm_base_ != nullptr) {
    xdg_wm_base_destroy(xdg_wm_base_);
    xdg_wm_base_ = nullptr;
  }
  if (output_ != nullptr) {
    wl_output_destroy(output_);
    output_ = nullptr;
  }
  if (seat_ != nullptr) {
    wl_seat_destroy(seat_);
    seat_ = nullptr;
  }
  if (compositor_ != nullptr) {
    wl_compositor_destroy(compositor_);
    compositor_ = nullptr;
  }
  if (registry_ != nullptr) {
    wl_registry_destroy(registry_);
    registry_ = nullptr;
  }
  if (display_ != nullptr) {
    wl_display_disconnect(display_);
    display_ = nullptr;
  }
  initialized_ = false;
}

void WaylandBackend::onRegistryGlobal(void* data,
                                      wl_registry* registry,
                                      uint32_t name,
                                      const char* interface,
                                      uint32_t version) {
  auto* self = static_cast<WaylandBackend*>(data);
  if (std::strcmp(interface, wl_compositor_interface.name) == 0) {
    self->compositor_ = static_cast<wl_compositor*>(
        wl_registry_bind(registry, name, &wl_compositor_interface,
                         std::min(version, 4u)));
  } else if (std::strcmp(interface, wl_seat_interface.name) == 0 &&
             self->seat_ == nullptr) {
    self->seat_ = static_cast<wl_seat*>(wl_registry_bind(
        registry, name, &wl_seat_interface, std::min(version, 7u)));
  } else if (std::strcmp(interface, wl_output_interface.name) == 0 &&
             self->output_ == nullptr) {
    const uint32_t bind_ver = std::min(version, 3u);
    self->output_ = static_cast<wl_output*>(
        wl_registry_bind(registry, name, &wl_output_interface, bind_ver));
    if (bind_ver >= 2) {
      static constexpr wl_output_listener kOutputListener = {
          .geometry = &WaylandBackend::onOutputGeometry,
          .mode = &WaylandBackend::onOutputMode,
          .done = &WaylandBackend::onOutputDone,
          .scale = &WaylandBackend::onOutputScale,
          .name = nullptr,
          .description = nullptr,
      };
      wl_output_add_listener(self->output_, &kOutputListener, self);
    }
  } else if (std::strcmp(interface, xdg_wm_base_interface.name) == 0) {
    self->xdg_wm_base_ = static_cast<xdg_wm_base*>(wl_registry_bind(
        registry, name, &xdg_wm_base_interface, std::min(version, 5u)));
    static constexpr xdg_wm_base_listener kWmBaseListener = {
        .ping = &WaylandBackend::onXdgWmBasePing,
    };
    xdg_wm_base_add_listener(self->xdg_wm_base_, &kWmBaseListener, self);
  } else if (std::strcmp(interface, zwlr_layer_shell_v1_interface.name) == 0) {
    self->layer_shell_ = static_cast<zwlr_layer_shell_v1*>(wl_registry_bind(
        registry, name, &zwlr_layer_shell_v1_interface, std::min(version, 4u)));
  }
}

void WaylandBackend::onRegistryGlobalRemove(void* data,
                                            wl_registry* registry,
                                            uint32_t name) {
  (void)data;
  (void)registry;
  (void)name;
}

void WaylandBackend::onXdgWmBasePing(void* data,
                                     xdg_wm_base* wm_base,
                                     uint32_t serial) {
  (void)data;
  xdg_wm_base_pong(wm_base, serial);
}

void WaylandBackend::onXdgSurfaceConfigure(void* data,
                                           xdg_surface* surface,
                                           uint32_t serial) {
  auto* entry = static_cast<ViewEntry*>(data);
  xdg_surface_ack_configure(surface, serial);
  entry->configured = true;
}

void WaylandBackend::onXdgToplevelConfigure(void* data,
                                            xdg_toplevel* toplevel,
                                            int32_t width,
                                            int32_t height,
                                            struct wl_array* states) {
  (void)toplevel;
  (void)states;
  auto* entry = static_cast<ViewEntry*>(data);
  entry->owner->handleConfigure(
      *entry, width > 0 ? static_cast<uint32_t>(width) : 0u,
      height > 0 ? static_cast<uint32_t>(height) : 0u);
}

void WaylandBackend::onXdgToplevelClose(void* data, xdg_toplevel* toplevel) {
  (void)toplevel;
  auto* entry = static_cast<ViewEntry*>(data);
  entry->closed = true;
  entry->owner->tracker_.setMode(entry->id, SurfaceMode::kHidden);
}

void WaylandBackend::onLayerSurfaceConfigure(void* data,
                                             zwlr_layer_surface_v1* surface,
                                             uint32_t serial,
                                             uint32_t width,
                                             uint32_t height) {
  auto* entry = static_cast<ViewEntry*>(data);
  zwlr_layer_surface_v1_ack_configure(surface, serial);
  entry->owner->handleConfigure(*entry, width, height);
}

void WaylandBackend::onLayerSurfaceClosed(void* data,
                                          zwlr_layer_surface_v1* surface) {
  (void)surface;
  auto* entry = static_cast<ViewEntry*>(data);
  entry->closed = true;
  entry->owner->tracker_.setMode(entry->id, SurfaceMode::kHidden);
}

void WaylandBackend::onOutputScale(void* data,
                                   wl_output* output,
                                   int32_t factor) {
  (void)output;
  auto* self = static_cast<WaylandBackend*>(data);
  self->output_scale_ = std::max(1, factor);
  for (auto& [id, entry] : self->views_) {
    (void)id;
    entry->scale = self->output_scale_;
    self->tracker_.setPixelRatio(entry->id, static_cast<double>(entry->scale));
    const SurfaceSize sz = self->tracker_.size(entry->id);
    if (sz.isValid()) {
      self->resizeEglWindow(*entry, sz.width, sz.height);
    }
  }
}

void WaylandBackend::onOutputGeometry(void* data,
                                      wl_output* output,
                                      int32_t x,
                                      int32_t y,
                                      int32_t physical_width,
                                      int32_t physical_height,
                                      int32_t subpixel,
                                      const char* make,
                                      const char* model,
                                      int32_t transform) {
  (void)data;
  (void)output;
  (void)x;
  (void)y;
  (void)physical_width;
  (void)physical_height;
  (void)subpixel;
  (void)make;
  (void)model;
  (void)transform;
}

void WaylandBackend::onOutputMode(void* data,
                                  wl_output* output,
                                  uint32_t flags,
                                  int32_t width,
                                  int32_t height,
                                  int32_t refresh) {
  (void)data;
  (void)output;
  (void)flags;
  (void)width;
  (void)height;
  (void)refresh;
}

void WaylandBackend::onOutputDone(void* data, wl_output* output) {
  (void)data;
  (void)output;
}

}  // namespace switch_launcher::embedder
