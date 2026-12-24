#pragma once

#include <cstdint>
#include <atomic>
#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "egl_session.h"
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
  double refreshRate() const override { return refresh_hz_; }
  void setDisplayChangedHandler(std::function<void()> handler) override {
    display_changed_ = std::move(handler);
  }
  void setPointerEventHandler(PointerEventHandler handler) override {
    pointer_handler_ = std::move(handler);
  }
  void setViewChangedHandler(ViewChangedHandler handler) override {
    view_changed_ = std::move(handler);
  }
  void setKeyboardHandler(KeyboardHandler handler) override {
    keyboard_handler_ = std::move(handler);
  }
  void setStopHandler(StopHandler handler) override {
    stop_handler_ = std::move(handler);
  }

  // Exposed for E2.2 input routing if needed.
  _XDisplay* xDisplay() const noexcept { return display_; }

 private:
  struct MonitorRect {
    int x = 0;
    int y = 0;
    int width = 0;
    int height = 0;
    double refresh_hz = 0.0;  // of its current mode, 0 if unknown
  };

  // The objects of one view.
  struct Surface {
    SurfaceRole role = SurfaceRole::kMain;
    unsigned long window = 0;    // X11 Window
    unsigned long colormap = 0;  // X11 Colormap
    void* egl_surface = nullptr;
  };

  using Views = ViewStore<Surface>;

  enum class Connection {
    kAlive,
    kBroken,    // Xlib failed, possibly on the raster thread
    kReported,  // the platform thread has said so
  };

  bool initEgl();
  void watchConnection();
  void reportLoss();
  void drainEvents();
  void sendKeyboard(const KeyboardInput& input);
  void internAtoms();
  MonitorRect queryPrimaryMonitor() const;
  void applyWindowHints(unsigned long window, const MonitorRect& rect);
  void setSteamOverlay(unsigned long window, uint32_t value);
  void setAcceptInput(unsigned long window, bool accept);
  void fitViewToMonitor(ViewId id);
  void resizeView(ViewId id, SurfaceSize size);
  void destroyView(Surface& surface);
  void shutdown();
  std::optional<ViewId> findByWindow(unsigned long window) const;

  X11EglBackendOptions options_;
  InputRouter input_router_;
  PointerEventHandler pointer_handler_;
  ViewChangedHandler view_changed_;
  std::function<void()> display_changed_;
  // Of the primary monitor, read again on every screen change.
  double refresh_hz_ = 0.0;
  StopHandler stop_handler_;
  KeyboardHandler keyboard_handler_;
  std::atomic<Connection> connection_{Connection::kAlive};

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

  // Null until initialize() succeeds.
  std::unique_ptr<EglSession> egl_;
  int native_visual_id_ = 0;

  // The lock only covers lookups and state changes, never a swap:
  // eglSwapBuffers may wait for the server and the platform thread must not
  // wait with it. Surfaces are destroyed by shutdown() alone,
  // once the engine's threads are gone, so a swap may use one unlocked.
  Views views_;
};

}  // namespace switch_launcher::embedder
