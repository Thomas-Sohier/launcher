#pragma once

#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "egl_session.h"
#include "surface_backend.h"
#include "wayland_connection.h"
#include "wayland_seat.h"

struct wl_array;
struct wl_callback;
struct wl_compositor;
struct wl_display;
struct wl_egl_window;
struct wl_output;
struct wl_registry;
struct wl_shm;
struct wl_surface;
struct xdg_surface;
struct xdg_toplevel;
struct xdg_wm_base;
struct zwlr_layer_shell_v1;
struct zwlr_layer_surface_v1;

namespace switch_launcher::embedder {

struct WaylandBackendOptions {
  // Optional Wayland socket name (e.g. GAMESCOPE_WAYLAND_DISPLAY). Empty uses
  // the default WAYLAND_DISPLAY environment variable.
  std::string socket_name;
  std::string app_id = "fl_launcher";
  std::string title = "Switch Launcher";
  std::string guide_namespace = "switch-launcher-guide";
  int default_width = 1280;
  int default_height = 720;
};

// Pure Wayland + EGL (EGL_KHR_platform_wayland) surface backend.
// Supports xdg_toplevel for kMain and zwlr_layer_shell_v1 (overlay) for kGuide.
class WaylandBackend final : public SurfaceBackend,
                             private WaylandSeatOwner {
 public:
  explicit WaylandBackend(WaylandBackendOptions options = {});
  ~WaylandBackend() override;

  WaylandBackend(const WaylandBackend&) = delete;
  WaylandBackend& operator=(const WaylandBackend&) = delete;

  bool initialize() override;
  bool createView(ViewId id, SurfaceRole role) override;

  std::optional<ViewState> view(ViewId id) const override;
  void setVisible(ViewId id, SurfaceMode mode) override;

  bool makeCurrent() override;
  bool makeResourceCurrent() override;
  bool clearCurrent() override;
  bool presentFrame(ViewId id, const std::function<void()>& draw) override;

  std::vector<int> pollFds() const override;
  void prepareEvents() override;
  void dispatchEvents(bool readable) override;
  void* resolveGlProc(const char* name) const override;
  double refreshRate() const override;
  bool frameCallbackPending() const override;
  void setFrameDoneHandler(std::function<void()> handler) override {
    frame_done_ = std::move(handler);
  }
  void setDisplayChangedHandler(std::function<void()> handler) override {
    display_changed_ = std::move(handler);
  }
  void setViewChangedHandler(ViewChangedHandler handler) override {
    view_changed_ = std::move(handler);
  }
  void setPointerEventHandler(PointerEventHandler handler) override {
    pointer_handler_ = std::move(handler);
  }
  void setKeyboardHandler(KeyboardHandler handler) override {
    keyboard_handler_ = std::move(handler);
  }
  void setStopHandler(StopHandler handler) override {
    stop_handler_ = std::move(handler);
  }

  bool hasXdgShell() const noexcept { return xdg_wm_base_ != nullptr; }
  bool hasLayerShell() const noexcept { return layer_shell_ != nullptr; }
  wl_display* display() const noexcept { return display_; }

 private:
  struct BufferResize {
    int width = 0;
    int height = 0;
    int scale = 1;
  };

  // The objects of one view. Heap-allocated: listeners point to it.
  struct Surface {
    ViewId id = kMainViewId;
    WaylandBackend* owner = nullptr;
    wl_surface* surface = nullptr;
    wl_egl_window* egl_window = nullptr;
    void* egl_surface = nullptr;  // EGLSurface (kept opaque in header)
    xdg_surface* xdg_surf = nullptr;
    xdg_toplevel* toplevel = nullptr;
    zwlr_layer_surface_v1* layer_surface = nullptr;
    // Pending while the handshake is kUnmapping.
    wl_callback* unmap_sync = nullptr;
    // Requested with a frame, null once the compositor called back.
    wl_callback* frame = nullptr;
    // wl_egl_window_resize is unsafe during a swap: the raster thread applies
    // it before the next frame.
    std::optional<BufferResize> resize;
  };

  struct Output {
    uint32_t name = 0;  // of the registry global
    wl_output* proxy = nullptr;
    int refresh_mhz = 0;  // 0 until its current mode is known
  };

  using Views = ViewStore<std::unique_ptr<Surface>>;

  std::optional<ViewId> viewOf(wl_surface* surface) const override;
  void keyboardInput(const KeyboardInput& input) override;
  void pointerEvents(
      const std::vector<NormalizedPointerEvent>& events) override;
  double scaleOf(ViewId id) const override;
  wl_compositor* compositor() const override { return compositor_; }
  wl_shm* shm() const override { return shm_; }

  bool initEgl();
  bool createRole(Surface& surface, SurfaceRole role);
  void destroyView(Surface& surface);
  void shutdown();
  void applyLayerInteractivity(Surface& surface, SurfaceMode mode);
  void applyInputRegion(Surface& surface, bool empty);
  void notifyViewChanged(ViewId id);
  // The three below expect the lock of views_ to be held.
  bool resizeView(Views::View& view, SurfaceSize size);  // true if it changed
  void requestResize(Views::View& view);
  void unmap(Surface& surface);
  static void dropFrameCallback(Surface& surface);

  // The first output: it gives the scale and takes the Guide.
  wl_output* firstOutput() const noexcept;
  void notifyDisplayChanged();

  // Wayland callbacks
  static void onRegistryGlobal(void* data,
                               wl_registry* registry,
                               uint32_t name,
                               const char* interface,
                               uint32_t version);
  static void onRegistryGlobalRemove(void* data,
                                     wl_registry* registry,
                                     uint32_t name);
  static void onXdgWmBasePing(void* data,
                              xdg_wm_base* wm_base,
                              uint32_t serial);
  static void onXdgSurfaceConfigure(void* data,
                                    xdg_surface* surface,
                                    uint32_t serial);
  static void onXdgToplevelConfigure(void* data,
                                     xdg_toplevel* toplevel,
                                     int32_t width,
                                     int32_t height,
                                     struct wl_array* states);
  static void onXdgToplevelClose(void* data, xdg_toplevel* toplevel);
  static void onLayerSurfaceConfigure(void* data,
                                      zwlr_layer_surface_v1* surface,
                                      uint32_t serial,
                                      uint32_t width,
                                      uint32_t height);
  static void onLayerSurfaceClosed(void* data, zwlr_layer_surface_v1* surface);
  static void onOutputScale(void* data, wl_output* output, int32_t factor);
  static void onOutputGeometry(void* data,
                               wl_output* output,
                               int32_t x,
                               int32_t y,
                               int32_t physical_width,
                               int32_t physical_height,
                               int32_t subpixel,
                               const char* make,
                               const char* model,
                               int32_t transform);
  static void onOutputMode(void* data,
                           wl_output* output,
                           uint32_t flags,
                           int32_t width,
                           int32_t height,
                           int32_t refresh);
  static void onOutputDone(void* data, wl_output* output);
  static void onUnmapSynced(void* data, wl_callback* callback, uint32_t serial);
  static void onFrameDone(void* data, wl_callback* callback, uint32_t time);
  static void onSurfaceEnter(void* data, wl_surface* surface, wl_output* output);
  static void onSurfaceLeave(void* data, wl_surface* surface, wl_output* output);

  WaylandBackendOptions options_;

  wl_display* display_ = nullptr;
  wl_registry* registry_ = nullptr;
  wl_compositor* compositor_ = nullptr;
  wl_shm* shm_ = nullptr;
  std::unique_ptr<WaylandSeat> seat_;
  std::vector<std::unique_ptr<Output>> outputs_;
  // The one the main surface is on, null before it is shown.
  wl_output* main_output_ = nullptr;
  xdg_wm_base* xdg_wm_base_ = nullptr;
  zwlr_layer_shell_v1* layer_shell_ = nullptr;
  int output_scale_ = 1;

  ViewChangedHandler view_changed_;
  std::function<void()> frame_done_;
  std::function<void()> display_changed_;
  StopHandler stop_handler_;
  KeyboardHandler keyboard_handler_;
  PointerEventHandler pointer_handler_;
  WaylandConnection connection_;

  // Null until initialize() succeeds.
  std::unique_ptr<EglSession> egl_;

  // The lock is held for a whole frame, swap included: unmapping the surface
  // meanwhile would let a buffer reach it before the next configure, a protocol
  // error. Swaps do not wait for vsync here (interval 0). Never dispatch
  // Wayland events while holding it: the listeners take it.
  Views views_;
};

}  // namespace switch_launcher::embedder
