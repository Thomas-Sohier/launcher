#pragma once

#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

#include "surface_backend.h"

struct wl_array;
struct wl_compositor;
struct wl_display;
struct wl_egl_window;
struct wl_output;
struct wl_registry;
struct wl_seat;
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
  bool above_applications_only = false;
};

// Pure Wayland + EGL (EGL_KHR_platform_wayland) surface backend.
// Supports xdg_toplevel for kMain and zwlr_layer_shell_v1 (overlay) for kGuide.
class WaylandBackend final : public SurfaceBackend {
 public:
  explicit WaylandBackend(WaylandBackendOptions options = {});
  ~WaylandBackend() override;

  WaylandBackend(const WaylandBackend&) = delete;
  WaylandBackend& operator=(const WaylandBackend&) = delete;

  bool initialize() override;
  bool createView(ViewId id, SurfaceRole role) override;

  bool makeCurrent(ViewId id) override;
  bool makeResourceCurrent() override;
  bool clearCurrent() override;
  bool present(ViewId id) override;

  void setVisible(ViewId id, SurfaceMode mode) override;
  SurfaceSize size(ViewId id) const override;
  bool aboveApplicationsOnly() const override;

  std::vector<int> pollFds() const override;
  void dispatchEvents() override;
  void* resolveGlProc(const char* name) const override;

  const SurfaceViewTracker& tracker() const noexcept { return tracker_; }

  bool hasXdgShell() const noexcept { return xdg_wm_base_ != nullptr; }
  bool hasLayerShell() const noexcept { return layer_shell_ != nullptr; }
  wl_display* display() const noexcept { return display_; }
  wl_seat* seat() const noexcept { return seat_; }

 private:
  struct ViewEntry {
    ViewId id = kMainViewId;
    SurfaceRole role = SurfaceRole::kMain;
    wl_surface* surface = nullptr;
    wl_egl_window* egl_window = nullptr;
    void* egl_surface = nullptr;  // EGLSurface (kept opaque in header)
    xdg_surface* xdg_surf = nullptr;
    xdg_toplevel* toplevel = nullptr;
    zwlr_layer_surface_v1* layer_surface = nullptr;
    int scale = 1;
    bool configured = false;
    bool closed = false;
    WaylandBackend* owner = nullptr;
  };

  bool initEgl();
  void destroyView(ViewEntry& entry);
  void shutdown();
  void applyLayerInteractivity(ViewEntry& entry, SurfaceMode mode);
  void applyInputRegion(ViewEntry& entry, bool empty);
  void unmapSurface(ViewEntry& entry);
  bool waitForConfigure(ViewEntry& entry, int timeout_ms);
  void handleConfigure(ViewEntry& entry, uint32_t width, uint32_t height);
  void resizeEglWindow(ViewEntry& entry, int logical_w, int logical_h);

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

  WaylandBackendOptions options_;
  SurfaceViewTracker tracker_;

  wl_display* display_ = nullptr;
  wl_registry* registry_ = nullptr;
  wl_compositor* compositor_ = nullptr;
  wl_seat* seat_ = nullptr;
  wl_output* output_ = nullptr;
  xdg_wm_base* xdg_wm_base_ = nullptr;
  zwlr_layer_shell_v1* layer_shell_ = nullptr;
  int output_scale_ = 1;

  // Opaque EGL handles to avoid exposing EGL/X11 headers in surface headers.
  void* egl_display_ = nullptr;
  void* egl_config_ = nullptr;
  void* egl_context_ = nullptr;
  void* egl_resource_context_ = nullptr;
  bool initialized_ = false;

  std::unordered_map<ViewId, std::unique_ptr<ViewEntry>> views_;
};

}  // namespace switch_launcher::embedder
