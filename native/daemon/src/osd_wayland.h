#pragma once

#include "protocol.h"

#include <cstdint>
#include <variant>
#include <vector>

struct wl_buffer;
struct wl_compositor;
struct wl_display;
struct wl_output;
struct wl_region;
struct wl_registry;
struct wl_shm;
struct wl_shm_pool;
struct wl_surface;
struct zwlr_layer_shell_v1;
struct zwlr_layer_surface_v1;

namespace switch_launcher::daemon {

/// Screen anchor zone for the native Wayland SHM mini-OSD.
enum class OsdPlacement {
  kTopLeft,
  kBottomCenter,
};

/// Pixel dimensions chosen for an OSD request.
struct OsdDimensions {
  int width = 0;
  int height = 0;
};

/// Where a kind of OSD is anchored.
OsdPlacement osdPlacementFor(OsdKind kind) noexcept;

/// How long [request] stays on screen: its own positive duration, else the
/// default of its kind, clamped to [100 ms, 60 s].
int64_t osdDurationMs(const OsdRequest& request) noexcept;

/// Arms [timer_fd] (a timerfd) once, replacing any pending expiry. 0 disarms.
bool armOsdTimer(int timer_fd, int64_t duration_ms) noexcept;

/// Consumes the expiry of a non-blocking timerfd. True if it had elapsed.
bool takeOsdExpiry(int timer_fd) noexcept;

/// The layer surface currently requested from the compositor.
struct OsdSurface {
  wl_surface* surface = nullptr;
  zwlr_layer_surface_v1* layer = nullptr;
  wl_region* input_region = nullptr;
  OsdPlacement placement = OsdPlacement::kTopLeft;
  int width = 0;
  int height = 0;
};

struct OsdHidden {};
/// Created, the latest buffer waits for the first configure: attaching one
/// before it is a protocol error.
struct OsdAwaitingConfigure {
  OsdSurface surface;
};
/// Configured, buffers are committed as soon as they are rendered.
struct OsdReady {
  OsdSurface surface;
};
using OsdState = std::variant<OsdHidden, OsdAwaitingConfigure, OsdReady>;

/// The surface of [state], or null when hidden.
const OsdSurface* osdSurfaceOf(const OsdState& state) noexcept;

/// Records an acknowledged configure. True when the awaiting buffer must now be
/// committed.
bool acknowledgeConfigure(OsdState& state) noexcept;

/// Returns the surface pixel size for a given OSD request.
OsdDimensions osdDimensionsFor(const OsdRequest& request) noexcept;

/// Renders [request] into a premultiplied ARGB32 CPU buffer using Cairo.
/// Safe to call headless without any Wayland server.
/// Returns true on success.
bool renderOsdToBuffer(const OsdRequest& request,
                       uint8_t* argb,
                       int width,
                       int height,
                       int stride);

/// Native Wayland SHM + Cairo mini-OSD rendered onto a dedicated
/// zwlr_layer_shell_v1 overlay surface with an empty input region.
///
/// Hiding destroys the surface (0 GPU cost, 0 Flutter wakeups).
class WaylandOsd {
 public:
  WaylandOsd() = default;
  ~WaylandOsd();

  WaylandOsd(const WaylandOsd&) = delete;
  WaylandOsd& operator=(const WaylandOsd&) = delete;

  /// Connects to $GAMESCOPE_WAYLAND_DISPLAY if set, otherwise $WAYLAND_DISPLAY,
  /// and binds wl_compositor, wl_shm, and zwlr_layer_shell_v1.
  bool connect();

  /// Disconnects and destroys all Wayland, SHM, and timerfd resources.
  void disconnect();

  bool isConnected() const noexcept { return display_ != nullptr; }
  bool isVisible() const noexcept { return osdSurfaceOf(state_) != nullptr; }

  /// Renders [request] via Cairo, attaches the SHM buffer, commits the layer
  /// surface, and arms the auto-hide timerfd.
  bool show(const OsdRequest& request);

  /// Destroys the layer surface, so the next show() goes through a fresh
  /// configure/ack_configure handshake.
  void hide();

  /// File descriptors (wl_display fd and timerfd) for epoll integration.
  std::vector<int> pollFds() const;

  /// Dispatches pending timerfd expirations and Wayland protocol events.
  void dispatchEvents();

  // Internal Wayland listener trampolines.
  void onRegistryGlobal(wl_registry* registry,
                        uint32_t name,
                        const char* interface,
                        uint32_t version);
  void onLayerSurfaceConfigure(zwlr_layer_surface_v1* layer_surface,
                               uint32_t serial,
                               uint32_t width,
                               uint32_t height);
  void onLayerSurfaceClosed(zwlr_layer_surface_v1* layer_surface);
  void onOutputMode(uint32_t flags, int32_t width, int32_t height);

 private:
  struct ShmSlot {
    int fd = -1;
    uint8_t* data = nullptr;
    size_t size = 0;
    int width = 0;
    int height = 0;
    int stride = 0;
    wl_shm_pool* pool = nullptr;
    wl_buffer* buffer = nullptr;
  };

  double uiScale() const noexcept;
  bool ensureSurface(OsdPlacement placement, int width, int height);
  void destroyObjects(const OsdSurface& surface);
  void destroySurface();
  bool ensureShmSlot(ShmSlot& slot, int width, int height);
  void destroyShmSlot(ShmSlot& slot);
  void destroyAllShmSlots();
  void commitBuffer(const OsdSurface& surface);

  wl_display* display_ = nullptr;
  wl_registry* registry_ = nullptr;
  wl_compositor* compositor_ = nullptr;
  wl_shm* shm_ = nullptr;
  wl_output* output_ = nullptr;
  zwlr_layer_shell_v1* layer_shell_ = nullptr;
  int output_width_ = 0;
  int output_height_ = 0;

  OsdState state_;

  // Double-buffered SHM slots: alternating wl_buffer handles guarantees that
  // Gamescope/wlroots re-uploads updated pixels on rapid volume/brightness steps.
  ShmSlot slots_[2];
  int active_slot_ = 0;

  int timer_fd_ = -1;
};

}  // namespace switch_launcher::daemon
