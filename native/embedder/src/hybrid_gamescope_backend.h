#pragma once

#include <memory>
#include <vector>

#include "surface_backend.h"
#include "wayland_backend.h"
#include "x11_egl_backend.h"

namespace switch_launcher::embedder {

// Composes X11EglBackend (view_id = 0, main fullscreen X11 window for
// GAMESCOPECTRL_BASELAYER_APPID) and WaylandBackend (view_id = 1, zero-copy
// wlr-layer-shell overlay on GAMESCOPE_WAYLAND_DISPLAY).
//
// Both sides use pure EGL with distinct EGLDisplay/EGLContext objects, and
// switching between them always clears the previously active backend's context
// first.
class HybridGamescopeBackend final : public SurfaceBackend {
 public:
  HybridGamescopeBackend(X11EglBackendOptions x11_options = {},
                         WaylandBackendOptions wayland_options = {});

  // Dependency-injection constructor for unit tests with mock backends.
  HybridGamescopeBackend(std::unique_ptr<SurfaceBackend> main_backend,
                         std::unique_ptr<SurfaceBackend> guide_backend);

  ~HybridGamescopeBackend() override = default;

  HybridGamescopeBackend(const HybridGamescopeBackend&) = delete;
  HybridGamescopeBackend& operator=(const HybridGamescopeBackend&) = delete;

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

  SurfaceBackend* mainBackend() const noexcept { return main_backend_.get(); }
  SurfaceBackend* guideBackend() const noexcept { return guide_backend_.get(); }

 private:
  SurfaceBackend* backendForView(ViewId id) const noexcept;
  void switchAwayFrom(SurfaceBackend* target);

  std::unique_ptr<SurfaceBackend> main_backend_;
  std::unique_ptr<SurfaceBackend> guide_backend_;
  SurfaceBackend* active_backend_ = nullptr;
};

}  // namespace switch_launcher::embedder
