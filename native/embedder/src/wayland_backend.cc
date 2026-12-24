#include "wayland_backend.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <wayland-client.h>
#include <wayland-egl.h>

#include <algorithm>
#include <cstring>
#include <iostream>
#include <vector>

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
  connection_.attach(display_);
  connection_.setLostHandler([this] {
    if (stop_handler_) {
      stop_handler_(StopReason::kDisplayLost);
    }
  });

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
  if (!outputs_.empty()) {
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

  if (role == SurfaceRole::kMain) {
    // To know which screen's refresh rate to report.
    static constexpr wl_surface_listener kSurfaceListener = {
        .enter = &WaylandBackend::onSurfaceEnter,
        .leave = &WaylandBackend::onSurfaceLeave,
    };
    wl_surface_add_listener(surface->surface, &kSurfaceListener, this);
  }

  const int scale = outputScale();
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

  const std::lock_guard<std::mutex> lock(views_.mutex);
  views_.views.emplace(
      id, Views::View{
              .state = {.mode = role == SurfaceRole::kMain
                                    ? SurfaceMode::kInteractive
                                    : SurfaceMode::kHidden,
                        .size = size},
              .surface = std::move(surface),
          });
  wl_display_flush(display_);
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
        .configure_bounds = nullptr,  // since version 4, not bound
        .wm_capabilities = nullptr,   // since version 5, not bound
    };
    xdg_toplevel_add_listener(surface.toplevel, &kToplevelListener, &surface);
    xdg_toplevel_set_app_id(surface.toplevel, options_.app_id.c_str());
    xdg_toplevel_set_title(surface.toplevel, options_.title.c_str());
    xdg_toplevel_set_fullscreen(surface.toplevel, nullptr);
    return true;
  }

  const Output* output = shownOutput();
  surface.layer_surface = zwlr_layer_shell_v1_get_layer_surface(
      layer_shell_, surface.surface,
      output == nullptr ? nullptr : output->proxy,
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
  // Interval 0: an interval of 1 would block the raster thread on a surface
  // the compositor does not draw. Frame callbacks pace (presentFrame).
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
  // Asked before the swap, whose commit carries it.
  if (surface.frame == nullptr) {
    static constexpr wl_callback_listener kFrameListener = {
        .done = &WaylandBackend::onFrameDone,
    };
    surface.frame = wl_surface_frame(surface.surface);
    wl_callback_add_listener(surface.frame, &kFrameListener, &surface);
  }
  const bool swapped = egl_->swapBuffers(surface.egl_surface);
  if (!swapped) {
    dropFrameCallback(surface);
  } else {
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
    // An unmap sends no end of touch. The seat calls nothing back that would
    // take the lock held here.
    if (seat_) {
      seat_->cancelGestures(id);
    }
    if (state.hide()) {
      unmap(surface);
    } else {
      wl_surface_commit(surface.surface);
    }
  } else {
    // After an unmap, this commit is what asks for the next configure.
    state.mode = mode;
    wl_surface_commit(surface.surface);
  }
  wl_display_flush(display_);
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

void WaylandBackend::prepareEvents() { connection_.prepare(); }

void WaylandBackend::dispatchEvents(bool readable) {
  connection_.dispatch(readable);
}

std::optional<ViewId> WaylandBackend::viewOf(wl_surface* surface) const {
  const std::lock_guard<std::mutex> lock(views_.mutex);
  for (const auto& [id, view] : views_.views) {
    if (view.surface->surface == surface) {
      return id;
    }
  }
  return std::nullopt;
}

void WaylandBackend::keyboardInput(const KeyboardInput& input) {
  if (keyboard_handler_) {
    keyboard_handler_(input);
  }
}

void WaylandBackend::pointerEvents(
    const std::vector<NormalizedPointerEvent>& events) {
  if (pointer_handler_) {
    pointer_handler_(events);
  }
}

double WaylandBackend::scaleOf(ViewId id) const {
  const auto view = views_.state(id);
  return view ? view->size.pixel_ratio : 1.0;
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

double WaylandBackend::refreshRate() const {
  const Output* output = shownOutput();
  return output == nullptr ? 0.0 : output->refresh_mhz / 1000.0;
}

bool WaylandBackend::frameCallbackPending() const {
  const std::lock_guard<std::mutex> lock(views_.mutex);
  return std::ranges::any_of(views_.views, [](const auto& entry) {
    const Views::View& view = entry.second;
    return view.surface->frame != nullptr && view.state.isPresentable();
  });
}

void WaylandBackend::dropFrameCallback(Surface& surface) {
  if (surface.frame != nullptr) {
    wl_callback_destroy(surface.frame);
    surface.frame = nullptr;
  }
}

const WaylandBackend::Output* WaylandBackend::shownOutput() const noexcept {
  for (const auto& output : outputs_) {
    if (output->proxy == main_output_) {
      return output.get();
    }
  }
  return outputs_.empty() ? nullptr : outputs_.front().get();
}

int WaylandBackend::outputScale() const noexcept {
  const Output* output = shownOutput();
  return output == nullptr ? 1 : output->scale;
}

void WaylandBackend::applyOutputScale() {
  const double scale = outputScale();
  std::vector<ViewId> resized;
  {
    const std::lock_guard<std::mutex> lock(views_.mutex);
    for (auto& [id, view] : views_.views) {
      SurfaceSize size = view.state.size;
      size.pixel_ratio = scale;
      if (resizeView(view, size)) {
        resized.push_back(id);
      }
    }
  }
  for (const ViewId id : resized) {
    notifyViewChanged(id);
  }
}

void WaylandBackend::onDisplayChanged() {
  applyOutputScale();
  if (display_changed_) {
    display_changed_();
  }
}

void WaylandBackend::unmap(Surface& surface) {
  // An unmapped surface gets no frame callback.
  dropFrameCallback(surface);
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

bool WaylandBackend::resizeView(Views::View& view, SurfaceSize size) {
  if (!view.state.resize(size)) {
    return false;
  }
  requestResize(view);
  return true;
}

void WaylandBackend::notifyViewChanged(ViewId id) {
  if (view_changed_) {
    view_changed_(id);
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
  dropFrameCallback(surface);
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
  for (const auto& output : outputs_) {
    wl_output_destroy(output->proxy);
  }
  outputs_.clear();
  main_output_ = nullptr;
  seat_.reset();
  if (shm_ != nullptr) {
    wl_shm_destroy(shm_);
    shm_ = nullptr;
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
    connection_.attach(nullptr);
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
  } else if (std::strcmp(interface, wl_shm_interface.name) == 0) {
    // Without a listener its events are simply dropped.
    self->shm_ = static_cast<wl_shm*>(
        wl_registry_bind(registry, name, &wl_shm_interface, 1));
  } else if (std::strcmp(interface, wl_seat_interface.name) == 0 &&
             self->seat_ == nullptr) {
    self->seat_ = std::make_unique<WaylandSeat>(
        static_cast<wl_seat*>(wl_registry_bind(
            registry, name, &wl_seat_interface,
            std::min(version, WaylandSeat::kMaxVersion))),
        *static_cast<WaylandSeatOwner*>(self));
  } else if (std::strcmp(interface, wl_output_interface.name) == 0) {
    auto output = std::make_unique<Output>();
    output->name = name;
    output->proxy = static_cast<wl_output*>(wl_registry_bind(
        registry, name, &wl_output_interface, std::min(version, 3u)));
    static constexpr wl_output_listener kOutputListener = {
        .geometry = &WaylandBackend::onOutputGeometry,
        .mode = &WaylandBackend::onOutputMode,
        .done = &WaylandBackend::onOutputDone,
        .scale = &WaylandBackend::onOutputScale,
        .name = nullptr,         // since version 4, not bound
        .description = nullptr,  // since version 4, not bound
    };
    wl_output_add_listener(output->proxy, &kOutputListener, self);
    self->outputs_.push_back(std::move(output));
  } else if (std::strcmp(interface, xdg_wm_base_interface.name) == 0) {
    // Versions 4 and 5 add toplevel events nobody handles here, and libwayland
    // aborts on an event without a listener.
    self->xdg_wm_base_ = static_cast<xdg_wm_base*>(wl_registry_bind(
        registry, name, &xdg_wm_base_interface, std::min(version, 3u)));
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
  (void)registry;
  auto* self = static_cast<WaylandBackend*>(data);
  const auto removed = std::ranges::find_if(
      self->outputs_,
      [name](const auto& output) { return output->name == name; });
  if (removed == self->outputs_.end()) {
    return;
  }
  if (self->main_output_ == (*removed)->proxy) {
    self->main_output_ = nullptr;
  }
  wl_output_destroy((*removed)->proxy);
  self->outputs_.erase(removed);
  self->onDisplayChanged();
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
  WaylandBackend* self = surface->owner;
  bool became_ready = false;
  {
    const std::lock_guard<std::mutex> lock(self->views_.mutex);
    Views::View* view = self->views_.find(surface->id);
    if (view == nullptr) {
      return;
    }
    const bool awaited = view->state.awaitsConfigure();
    if (!view->state.configure()) {
      return;
    }
    xdg_surface_ack_configure(xdg, serial);
    became_ready = awaited;
  }
  if (became_ready) {
    self->notifyViewChanged(surface->id);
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
  bool resized = false;
  {
    const std::lock_guard<std::mutex> lock(self->views_.mutex);
    if (Views::View* view = self->views_.find(surface->id)) {
      resized = self->resizeView(
          *view, {.width = width,
                  .height = height,
                  .pixel_ratio = view->state.size.pixel_ratio});
    }
  }
  if (resized) {
    self->notifyViewChanged(surface->id);
  }
}

void WaylandBackend::onXdgToplevelClose(void* data, xdg_toplevel* toplevel) {
  (void)toplevel;
  // Only the main view has a toplevel.
  auto* surface = static_cast<Surface*>(data);
  WaylandBackend* self = surface->owner;
  {
    const std::lock_guard<std::mutex> lock(self->views_.mutex);
    if (Views::View* view = self->views_.find(surface->id)) {
      view->state.close();
    }
  }
  if (self->stop_handler_) {
    self->stop_handler_(StopReason::kWindowClosed);
  }
}

void WaylandBackend::onLayerSurfaceConfigure(void* data,
                                             zwlr_layer_surface_v1* layer,
                                             uint32_t serial,
                                             uint32_t width,
                                             uint32_t height) {
  auto* surface = static_cast<Surface*>(data);
  WaylandBackend* self = surface->owner;
  bool changed = false;
  {
    const std::lock_guard<std::mutex> lock(self->views_.mutex);
    Views::View* view = self->views_.find(surface->id);
    if (view == nullptr) {
      return;
    }
    const bool awaited = view->state.awaitsConfigure();
    if (!view->state.configure()) {
      return;
    }
    zwlr_layer_surface_v1_ack_configure(layer, serial);
    const bool resized = self->resizeView(
        *view, {.width = static_cast<int>(width),
                .height = static_cast<int>(height),
                .pixel_ratio = view->state.size.pixel_ratio});
    changed = awaited || resized;
  }
  if (changed) {
    self->notifyViewChanged(surface->id);
  }
}

// The surface is gone for good, typically with its output: forget the view, the
// next createView() makes another one.
void WaylandBackend::onLayerSurfaceClosed(void* data,
                                          zwlr_layer_surface_v1* layer) {
  (void)layer;
  auto* surface = static_cast<Surface*>(data);
  WaylandBackend* self = surface->owner;
  const ViewId id = surface->id;
  {
    const std::lock_guard<std::mutex> lock(self->views_.mutex);
    if (Views::View* view = self->views_.find(id)) {
      self->destroyView(*view->surface);
      self->views_.views.erase(id);  // Frees `surface`.
    }
  }
  if (self->seat_) {
    self->seat_->surfaceDestroyed(id);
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

void WaylandBackend::onFrameDone(void* data,
                                 wl_callback* callback,
                                 uint32_t time) {
  (void)callback;
  (void)time;
  auto* surface = static_cast<Surface*>(data);
  WaylandBackend* self = surface->owner;
  {
    const std::lock_guard<std::mutex> lock(self->views_.mutex);
    dropFrameCallback(*surface);
  }
  if (self->frame_done_) {
    self->frame_done_();
  }
}

void WaylandBackend::onSurfaceEnter(void* data,
                                    wl_surface* surface,
                                    wl_output* output) {
  (void)surface;
  auto* self = static_cast<WaylandBackend*>(data);
  self->main_output_ = output;
  self->onDisplayChanged();
}

void WaylandBackend::onSurfaceLeave(void* data,
                                    wl_surface* surface,
                                    wl_output* output) {
  // Also sent when a game covers the home: its screen is still the right one.
  (void)data;
  (void)surface;
  (void)output;
}

void WaylandBackend::onOutputScale(void* data,
                                   wl_output* output,
                                   int32_t factor) {
  auto* self = static_cast<WaylandBackend*>(data);
  for (const auto& known : self->outputs_) {
    if (known->proxy == output) {
      known->scale = std::max(1, factor);
    }
  }
  self->applyOutputScale();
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
  (void)width;
  (void)height;
  if ((flags & WL_OUTPUT_MODE_CURRENT) == 0) {
    return;
  }
  auto* self = static_cast<WaylandBackend*>(data);
  for (const auto& known : self->outputs_) {
    if (known->proxy == output && known->refresh_mhz != refresh) {
      known->refresh_mhz = refresh;
      self->onDisplayChanged();
    }
  }
}

void WaylandBackend::onOutputDone(void* data, wl_output* output) {
  (void)data;
  (void)output;
}

}  // namespace switch_launcher::embedder
