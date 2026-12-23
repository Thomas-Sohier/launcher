#pragma once

#include "protocol.h"

#include <cstdint>
#include <optional>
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

/// Pure, testable state machine tracking the active OSD request, placement,
/// replacement semantics, and auto-hide deadline.
class OsdTimerState {
 public:
  static constexpr int64_t kVolumeBrightnessDurationMs = 1500;
  static constexpr int64_t kBatteryToastDurationMs = 4000;
  static constexpr int64_t kMinDurationMs = 100;
  static constexpr int64_t kMaxDurationMs = 60000;

  static constexpr int64_t defaultDurationMs(OsdKind kind) noexcept {
    switch (kind) {
      case OsdKind::kVolume:
      case OsdKind::kBrightness:
        return kVolumeBrightnessDurationMs;
      case OsdKind::kBattery:
      case OsdKind::kToast:
      case OsdKind::kInfo:
      case OsdKind::kError:
        return kBatteryToastDurationMs;
    }
    return kBatteryToastDurationMs;
  }

  static constexpr OsdPlacement placementFor(OsdKind kind) noexcept {
    switch (kind) {
      case OsdKind::kVolume:
      case OsdKind::kBrightness:
        return OsdPlacement::kTopLeft;
      case OsdKind::kBattery:
      case OsdKind::kToast:
      case OsdKind::kInfo:
      case OsdKind::kError:
        return OsdPlacement::kBottomCenter;
    }
    return OsdPlacement::kBottomCenter;
  }

  /// Displays [request] at [now_ms], cleanly replacing any active OSD.
  void show(const OsdRequest& request, int64_t now_ms);

  /// Advances the state machine to [now_ms]. Returns true exactly once when
  /// the active OSD expires and should be hidden.
  bool tick(int64_t now_ms) noexcept;

  /// Explicitly clears the active OSD.
  void hide() noexcept;

  bool active() const noexcept { return active_; }
  const std::optional<OsdRequest>& current() const noexcept { return current_; }
  OsdPlacement placement() const noexcept { return placement_; }
  int64_t startedAtMs() const noexcept { return started_at_ms_; }
  int64_t expiresAtMs() const noexcept { return expires_at_ms_; }
  int64_t durationMs() const noexcept { return duration_ms_; }
  int64_t remainingMs(int64_t now_ms) const noexcept;

 private:
  bool active_ = false;
  std::optional<OsdRequest> current_;
  OsdPlacement placement_ = OsdPlacement::kTopLeft;
  int64_t started_at_ms_ = 0;
  int64_t expires_at_ms_ = 0;
  int64_t duration_ms_ = 0;
};

/// Pure state machine tracking zwlr_layer_surface_v1 configure/ack/unmap
/// gating so a buffer is never attached or committed before the compositor
/// sends configure + ack_configure (including after hide/unmap or recreation).
class OsdSurfaceState {
 public:
  void onSurfaceCreated() noexcept {
    configured_ = false;
    pending_commit_ = false;
  }

  /// Marks a rendered buffer as ready to commit. Returns true only when the
  /// surface is already configured and safe to attach/commit immediately.
  bool requestCommit() noexcept {
    pending_commit_ = true;
    return configured_;
  }

  /// Records that a configure event was acknowledged. Returns true if a
  /// deferred buffer commit should now be flushed to the surface.
  bool onConfigureAcked() noexcept {
    configured_ = true;
    return pending_commit_;
  }

  void onBufferCommitted() noexcept { pending_commit_ = false; }

  /// Resets configure state whenever the surface is unmapped or destroyed.
  void onUnmapped() noexcept {
    configured_ = false;
    pending_commit_ = false;
  }

  bool configured() const noexcept { return configured_; }
  bool pendingCommit() const noexcept { return pending_commit_; }

 private:
  bool configured_ = false;
  bool pending_commit_ = false;
};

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
/// When hidden, the surface receives a null buffer and is unmapped (0 GPU cost,
/// 0 Flutter wakeups).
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

  bool isConnected() const noexcept { return connected_; }
  bool isVisible() const noexcept { return timer_state_.active(); }
  const OsdTimerState& timerState() const noexcept { return timer_state_; }

  /// Renders [request] via Cairo, attaches the SHM buffer, commits the layer
  /// surface, and arms the auto-hide timerfd.
  bool show(const OsdRequest& request);

  /// Unmaps and destroys the layer surface so the next show() goes through a
  /// fresh configure/ack_configure handshake.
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
  void destroySurface();
  bool ensureShmSlot(ShmSlot& slot, int width, int height);
  void destroyShmSlot(ShmSlot& slot);
  void destroyAllShmSlots();
  void commitPendingBuffer();
  bool armTimer(int64_t duration_ms);
  void disarmTimer();
  static int64_t monotonicNowMs() noexcept;

  wl_display* display_ = nullptr;
  wl_registry* registry_ = nullptr;
  wl_compositor* compositor_ = nullptr;
  wl_shm* shm_ = nullptr;
  wl_output* output_ = nullptr;
  zwlr_layer_shell_v1* layer_shell_ = nullptr;
  int output_width_ = 0;
  int output_height_ = 0;

  wl_surface* surface_ = nullptr;
  zwlr_layer_surface_v1* layer_surface_ = nullptr;
  wl_region* empty_input_region_ = nullptr;
  OsdPlacement surface_placement_ = OsdPlacement::kTopLeft;
  int surface_width_ = 0;
  int surface_height_ = 0;
  OsdSurfaceState surface_state_;

  // Double-buffered SHM slots: alternating wl_buffer handles guarantees that
  // Gamescope/wlroots re-uploads updated pixels on rapid volume/brightness steps.
  ShmSlot slots_[2];
  int active_slot_ = 0;

  int timer_fd_ = -1;
  bool connected_ = false;
  OsdTimerState timer_state_;
};

}  // namespace switch_launcher::daemon
