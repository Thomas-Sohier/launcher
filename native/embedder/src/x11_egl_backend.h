#pragma once

#include <cstdint>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

#include "input_router.h"
#include "surface_backend.h"

struct _XDisplay;

namespace switch_launcher::embedder {

struct X11EglBackendOptions {
  std::string display_name;
  std::string title = "Switch Launcher";
  std::string app_class = "fl_launcher";
  int default_width = 1280;
  int default_height = 720;
  // Support STEAM_OVERLAY (CARDINAL 32) if a kGuide view is created on X11.
  bool steam_overlay_support = true;
  // Optional STEAM_GAME atom value for gamescope baselayer targeting.
  uint32_t steam_game_id = 0;
  bool above_applications_only = false;
};

// Pure X11 + EGL_KHR_platform_x11 surface backend.
// Zero GLX, zero GTK, zero glReadPixels.
class X11EglBackend final : public SurfaceBackend {
 public:
  explicit X11EglBackend(X11EglBackendOptions options = {});
  ~X11EglBackend() override;

  X11EglBackend(const X11EglBackend&) = delete;
  X11EglBackend& operator=(const X11EglBackend&) = delete;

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
  void setPointerEventHandler(PointerEventHandler handler) override {
    pointer_handler_ = std::move(handler);
  }
  void setResizeHandler(ResizeHandler handler) override {
    resize_handler_ = std::move(handler);
  }

  const SurfaceViewTracker& tracker() const noexcept { return tracker_; }

  // Exposed for E2.2 input routing if needed.
  _XDisplay* xDisplay() const noexcept { return display_; }

 private:
  struct MonitorRect {
    int x = 0;
    int y = 0;
    int width = 0;
    int height = 0;
  };

  struct ViewEntry {
    ViewId id = kMainViewId;
    SurfaceRole role = SurfaceRole::kMain;
    unsigned long window = 0;    // X11 Window
    unsigned long colormap = 0;  // X11 Colormap
    void* egl_surface = nullptr;
    bool mapped = false;
  };

  bool initEgl();
  void internAtoms();
  MonitorRect queryPrimaryMonitor() const;
  void applyWindowHints(ViewEntry& entry, const MonitorRect& rect);
  void setSteamOverlay(unsigned long window, uint32_t value);
  void setAcceptInput(unsigned long window, bool accept);
  void fitViewToMonitor(ViewEntry& entry);
  void destroyView(ViewEntry& entry);
  void shutdown();
  ViewEntry* findByWindow(unsigned long window);

  X11EglBackendOptions options_;
  SurfaceViewTracker tracker_;
  InputRouter input_router_;
  PointerEventHandler pointer_handler_;
  ResizeHandler resize_handler_;

  _XDisplay* display_ = nullptr;
  int screen_ = 0;
  unsigned long root_window_ = 0;
  bool has_xrandr_ = false;
  int xrandr_event_base_ = 0;
  bool has_xi_ = false;
  int xi_opcode_ = 0;

  // Interned X11 atoms (stored as unsigned long to avoid leaking Xlib headers).
  unsigned long atom_wm_protocols_ = 0;
  unsigned long atom_wm_delete_window_ = 0;
  unsigned long atom_net_wm_state_ = 0;
  unsigned long atom_net_wm_state_fullscreen_ = 0;
  unsigned long atom_net_wm_window_type_ = 0;
  unsigned long atom_net_wm_window_type_normal_ = 0;
  unsigned long atom_net_wm_pid_ = 0;
  unsigned long atom_motif_wm_hints_ = 0;
  unsigned long atom_steam_overlay_ = 0;
  unsigned long atom_steam_game_ = 0;

  void* egl_display_ = nullptr;
  void* egl_config_ = nullptr;
  void* egl_context_ = nullptr;
  void* egl_resource_context_ = nullptr;
  int native_visual_id_ = 0;
  bool initialized_ = false;

  std::unordered_map<ViewId, std::unique_ptr<ViewEntry>> views_;
};

}  // namespace switch_launcher::embedder
