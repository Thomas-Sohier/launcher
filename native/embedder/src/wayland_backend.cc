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

constexpr uint32_t kAllEdgesAnchor =
    ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP | ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT |
    ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM | ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT;

}  // namespace

WaylandBackend::WaylandBackend(WaylandBackendOptions options)
    : options_(std::move(options)) {}

WaylandBackend::~WaylandBackend() { shutdown(); }

bool WaylandBackend::initialize() {
  if (egl_ != nullptr) {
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
  return true;
}

bool WaylandBackend::initEgl() {
  egl_ = EglSession::create(
      EGL_PLATFORM_WAYLAND_KHR, display_,
      [](void*, std::span<void* const> configs) { return configs.front(); });
  return egl_ != nullptr;
}

bool WaylandBackend::createView(ViewId id, SurfaceRole role) {
  if (egl_ == nullptr || views_.state(id)) {
    return false;
  }
  if (role == SurfaceRole::kMain && xdg_wm_base_ == nullptr) {
    return false;
  }
  if (role == SurfaceRole::kGuide && layer_shell_ == nullptr) {
    return false;
  }

  auto surface = std::make_unique<Surface>();
  surface->id = id;
  surface->owner = this;
  surface->surface = wl_compositor_create_surface(compositor_);
  if (surface->surface == nullptr) {
    return false;
  }

  const int scale = std::max(1, output_scale_);
  const SurfaceSize size{
      .width = std::max(1, options_.default_width),
      .height = std::max(1, options_.default_height),
      .pixel_ratio = static_cast<double>(scale),
  };
  if (!createRole(*surface, role)) {
    destroyView(*surface);
    return false;
  }

  surface->egl_window = wl_egl_window_create(
      surface->surface, size.physicalWidth(), size.physicalHeight());
  if (surface->egl_window == nullptr) {
    destroyView(*surface);
    return false;
  }
  surface->egl_surface = egl_->createWindowSurface(
      reinterpret_cast<std::uintptr_t>(surface->egl_window));
  if (surface->egl_surface == nullptr) {
    destroyView(*surface);
    return false;
  }

  wl_surface_set_buffer_scale(surface->surface, scale);
  // Mandatory initial empty commit (no buffer attached) before configure.
  wl_surface_commit(surface->surface);

  {
    const std::lock_guard<std::mutex> lock(views_.mutex);
    views_.views.emplace(
        id, Views::View{
                .state = {.mode = role == SurfaceRole::kMain
                                      ? SurfaceMode::kInteractive
                                      : SurfaceMode::kHidden,
                          .size = size},
                .surface = std::move(surface),
            });
  }

  if (!waitForConfigure(id, 150)) {
    std::cerr << "[embedder] wayland view " << id
              << " not yet configured after initial commit\n";
  }
  return true;
}

bool WaylandBackend::createRole(Surface& surface, SurfaceRole role) {
  if (role == SurfaceRole::kMain) {
    surface.xdg_surf =
        xdg_wm_base_get_xdg_surface(xdg_wm_base_, surface.surface);
    if (surface.xdg_surf == nullptr) {
      return false;
    }

    static constexpr xdg_surface_listener kXdgSurfaceListener = {
        .configure = &WaylandBackend::onXdgSurfaceConfigure,
    };
    xdg_surface_add_listener(surface.xdg_surf, &kXdgSurfaceListener, &surface);

    surface.toplevel = xdg_surface_get_toplevel(surface.xdg_surf);
    if (surface.toplevel == nullptr) {
      return false;
    }

    static constexpr xdg_toplevel_listener kToplevelListener = {
        .configure = &WaylandBackend::onXdgToplevelConfigure,
        .close = &WaylandBackend::onXdgToplevelClose,
        .configure_bounds = nullptr,
        .wm_capabilities = nullptr,
    };
    xdg_toplevel_add_listener(surface.toplevel, &kToplevelListener, &surface);
    xdg_toplevel_set_app_id(surface.toplevel, options_.app_id.c_str());
    xdg_toplevel_set_title(surface.toplevel, options_.title.c_str());
    xdg_toplevel_set_fullscreen(surface.toplevel, nullptr);
    return true;
  }

  surface.layer_surface = zwlr_layer_shell_v1_get_layer_surface(
      layer_shell_, surface.surface, output_,
      ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY, options_.guide_namespace.c_str());
  if (surface.layer_surface == nullptr) {
    return false;
  }

  static constexpr zwlr_layer_surface_v1_listener kLayerListener = {
      .configure = &WaylandBackend::onLayerSurfaceConfigure,
      .closed = &WaylandBackend::onLayerSurfaceClosed,
  };
  zwlr_layer_surface_v1_add_listener(surface.layer_surface, &kLayerListener,
                                     &surface);
  zwlr_layer_surface_v1_set_anchor(surface.layer_surface, kAllEdgesAnchor);
  zwlr_layer_surface_v1_set_size(surface.layer_surface, 0, 0);
  zwlr_layer_surface_v1_set_exclusive_zone(surface.layer_surface, 0);
  zwlr_layer_surface_v1_set_keyboard_interactivity(
      surface.layer_surface, ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE);
  // Start passive and unmapped with an empty input region until explicitly
  // shown.
  applyInputRegion(surface, true);
  return true;
}

std::optional<ViewState> WaylandBackend::view(ViewId id) const {
  return views_.state(id);
}

bool WaylandBackend::makeCurrent() {
  if (egl_ == nullptr) {
    return false;
  }
  const std::lock_guard<std::mutex> lock(views_.mutex);
  const Views::View* main = views_.find(kMainViewId);
  if (main == nullptr) {
    return false;
  }
  // Frame pacing on Wayland is driven by wl_surface_frame / scheduler so
  // eglSwapBuffers never stalls on unmapped surfaces.
  return egl_->makeCurrent(main->surface->egl_surface, 0);
}

bool WaylandBackend::makeResourceCurrent() {
  return egl_ != nullptr && egl_->makeResourceCurrent();
}

bool WaylandBackend::clearCurrent() {
  return egl_ == nullptr || egl_->clearCurrent();
}

bool WaylandBackend::presentFrame(ViewId id,
                                  const std::function<void()>& draw) {
  if (egl_ == nullptr) {
    return false;
  }
  const std::lock_guard<std::mutex> lock(views_.mutex);
  Views::View* view = views_.find(id);
  if (view == nullptr || !view->state.isPresentable()) {
    return true;
  }

  Surface& surface = *view->surface;
  if (surface.resize) {
    wl_egl_window_resize(surface.egl_window, surface.resize->width,
                         surface.resize->height, 0, 0);
    wl_surface_set_buffer_scale(surface.surface, surface.resize->scale);
    surface.resize.reset();
  }
  if (!egl_->makeCurrent(surface.egl_surface, 0)) {
    return false;
  }
  if (draw) {
    draw();
  }
  const bool swapped = egl_->swapBuffers(surface.egl_surface);
  if (swapped) {
    view->state.presented();
    wl_display_flush(display_);
  }
  // Outside the lock only the main surface stays current, so that the
  // platform thread may destroy any other one.
  const Views::View* main = views_.find(kMainViewId);
  if (id != kMainViewId && main != nullptr) {
    egl_->makeCurrent(main->surface->egl_surface, 0);
  }
  return swapped;
}

void WaylandBackend::setVisible(ViewId id, SurfaceMode mode) {
  {
    const std::lock_guard<std::mutex> lock(views_.mutex);
    Views::View* view = views_.find(id);
    if (view == nullptr) {
      return;
    }
    ViewState& state = view->state;
    Surface& surface = *view->surface;
    if (state.handshake == Handshake::kClosed) {
      state.mode = mode;
      return;
    }
    if (mode == SurfaceMode::kHidden && !state.isVisible()) {
      return;
    }
    if (surface.layer_surface != nullptr) {
      applyLayerInteractivity(surface, mode);
    }
    applyInputRegion(surface, mode != SurfaceMode::kInteractive);
    if (mode == SurfaceMode::kHidden) {
      if (state.hide()) {
        unmap(surface);
      } else {
        wl_surface_commit(surface.surface);
      }
    } else {
      state.mode = mode;
      wl_surface_commit(surface.surface);
    }
    wl_display_flush(display_);
  }
  if (mode != SurfaceMode::kHidden) {
    waitForConfigure(id, 150);
  }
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
  return EglSession::resolveGlProc(name);
}

void WaylandBackend::applyLayerInteractivity(Surface& surface,
                                             SurfaceMode mode) {
  const uint32_t interactivity =
      mode == SurfaceMode::kInteractive
          ? ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_EXCLUSIVE
          : ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE;
  zwlr_layer_surface_v1_set_keyboard_interactivity(surface.layer_surface,
                                                   interactivity);
}

void WaylandBackend::applyInputRegion(Surface& surface, bool empty) {
  if (empty) {
    wl_region* region = wl_compositor_create_region(compositor_);
    wl_surface_set_input_region(surface.surface, region);
    wl_region_destroy(region);
  } else {
    wl_surface_set_input_region(surface.surface, nullptr);
  }
}

void WaylandBackend::unmap(Surface& surface) {
  wl_surface_attach(surface.surface, nullptr, 0, 0);
  wl_surface_commit(surface.surface);
  // Configures sent before the server saw the unmap must be ignored:
  // acknowledging one is a protocol error.
  static constexpr wl_callback_listener kSyncListener = {
      .done = &WaylandBackend::onUnmapSynced,
  };
  surface.unmap_sync = wl_display_sync(display_);
  wl_callback_add_listener(surface.unmap_sync, &kSyncListener, &surface);
}

bool WaylandBackend::waitForConfigure(ViewId id, int timeout_ms) {
  const auto configured = [this, id] {
    const auto state = views_.state(id);
    return !state || !state->awaitsConfigure();
  };
  if (configured()) {
    return true;
  }
  if (wl_display_roundtrip(display_) < 0) {
    return false;
  }
  const int fd = wl_display_get_fd(display_);
  if (fd < 0) {
    return configured();
  }
  int remaining_ms = timeout_ms;
  constexpr int kStepMs = 5;
  while (!configured() && remaining_ms > 0) {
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
  return configured();
}

void WaylandBackend::resizeView(Views::View& view, SurfaceSize size) {
  if (view.state.resize(size)) {
    requestResize(view);
  }
}

void WaylandBackend::requestResize(Views::View& view) {
  const SurfaceSize& size = view.state.size;
  view.surface->resize = BufferResize{
      .width = size.physicalWidth(),
      .height = size.physicalHeight(),
      .scale = static_cast<int>(size.pixel_ratio),
  };
}

void WaylandBackend::destroyView(Surface& surface) {
  if (surface.unmap_sync != nullptr) {
    wl_callback_destroy(surface.unmap_sync);
    surface.unmap_sync = nullptr;
  }
  if (surface.egl_surface != nullptr && egl_ != nullptr) {
    egl_->destroySurface(surface.egl_surface);
    surface.egl_surface = nullptr;
  }
  if (surface.egl_window != nullptr) {
    wl_egl_window_destroy(surface.egl_window);
    surface.egl_window = nullptr;
  }
  if (surface.layer_surface != nullptr) {
    zwlr_layer_surface_v1_destroy(surface.layer_surface);
    surface.layer_surface = nullptr;
  }
  if (surface.toplevel != nullptr) {
    xdg_toplevel_destroy(surface.toplevel);
    surface.toplevel = nullptr;
  }
  if (surface.xdg_surf != nullptr) {
    xdg_surface_destroy(surface.xdg_surf);
    surface.xdg_surf = nullptr;
  }
  if (surface.surface != nullptr) {
    wl_surface_destroy(surface.surface);
    surface.surface = nullptr;
  }
}

void WaylandBackend::shutdown() {
  clearCurrent();

  {
    const std::lock_guard<std::mutex> lock(views_.mutex);
    for (auto& [id, view] : views_.views) {
      destroyView(*view.surface);
    }
    views_.views.clear();
  }

  egl_.reset();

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
                                           xdg_surface* xdg,
                                           uint32_t serial) {
  auto* surface = static_cast<Surface*>(data);
  Views& views = surface->owner->views_;
  const std::lock_guard<std::mutex> lock(views.mutex);
  Views::View* view = views.find(surface->id);
  if (view == nullptr || view->state.configure()) {
    xdg_surface_ack_configure(xdg, serial);
  }
}

void WaylandBackend::onXdgToplevelConfigure(void* data,
                                            xdg_toplevel* toplevel,
                                            int32_t width,
                                            int32_t height,
                                            struct wl_array* states) {
  (void)toplevel;
  (void)states;
  // Only the size: xdg_surface.configure, which follows, is the handshake.
  auto* surface = static_cast<Surface*>(data);
  WaylandBackend* self = surface->owner;
  const std::lock_guard<std::mutex> lock(self->views_.mutex);
  if (Views::View* view = self->views_.find(surface->id)) {
    self->resizeView(*view, {.width = width,
                             .height = height,
                             .pixel_ratio = view->state.size.pixel_ratio});
  }
}

void WaylandBackend::onXdgToplevelClose(void* data, xdg_toplevel* toplevel) {
  (void)toplevel;
  auto* surface = static_cast<Surface*>(data);
  Views& views = surface->owner->views_;
  const std::lock_guard<std::mutex> lock(views.mutex);
  if (Views::View* view = views.find(surface->id)) {
    view->state.close();
  }
}

void WaylandBackend::onLayerSurfaceConfigure(void* data,
                                             zwlr_layer_surface_v1* layer,
                                             uint32_t serial,
                                             uint32_t width,
                                             uint32_t height) {
  auto* surface = static_cast<Surface*>(data);
  WaylandBackend* self = surface->owner;
  const std::lock_guard<std::mutex> lock(self->views_.mutex);
  Views::View* view = self->views_.find(surface->id);
  if (view == nullptr || !view->state.configure()) {
    return;
  }
  zwlr_layer_surface_v1_ack_configure(layer, serial);
  self->resizeView(*view, {.width = static_cast<int>(width),
                           .height = static_cast<int>(height),
                           .pixel_ratio = view->state.size.pixel_ratio});
}

void WaylandBackend::onLayerSurfaceClosed(void* data,
                                          zwlr_layer_surface_v1* layer) {
  (void)layer;
  auto* surface = static_cast<Surface*>(data);
  Views& views = surface->owner->views_;
  const std::lock_guard<std::mutex> lock(views.mutex);
  if (Views::View* view = views.find(surface->id)) {
    view->state.close();
  }
}

void WaylandBackend::onUnmapSynced(void* data,
                                   wl_callback* callback,
                                   uint32_t serial) {
  (void)serial;
  auto* surface = static_cast<Surface*>(data);
  Views& views = surface->owner->views_;
  const std::lock_guard<std::mutex> lock(views.mutex);
  wl_callback_destroy(callback);
  surface->unmap_sync = nullptr;
  if (Views::View* view = views.find(surface->id)) {
    view->state.unmapAcknowledged();
  }
}

void WaylandBackend::onOutputScale(void* data,
                                   wl_output* output,
                                   int32_t factor) {
  (void)output;
  auto* self = static_cast<WaylandBackend*>(data);
  self->output_scale_ = std::max(1, factor);
  const std::lock_guard<std::mutex> lock(self->views_.mutex);
  for (auto& [id, view] : self->views_.views) {
    SurfaceSize size = view.state.size;
    size.pixel_ratio = static_cast<double>(self->output_scale_);
    self->resizeView(view, size);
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
