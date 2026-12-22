#include "hybrid_gamescope_backend.h"

#include <cstdlib>

namespace switch_launcher::embedder {
namespace {

WaylandBackendOptions resolveWaylandOptions(WaylandBackendOptions opts) {
  if (opts.socket_name.empty()) {
    if (const char* gamescope_sock = std::getenv("GAMESCOPE_WAYLAND_DISPLAY");
        gamescope_sock != nullptr && gamescope_sock[0] != '\0') {
      opts.socket_name = gamescope_sock;
    }
  }
  opts.above_applications_only = true;
  return opts;
}

}  // namespace

HybridGamescopeBackend::HybridGamescopeBackend(
    X11EglBackendOptions x11_options,
    WaylandBackendOptions wayland_options)
    : main_backend_(std::make_unique<X11EglBackend>(std::move(x11_options))),
      guide_backend_(std::make_unique<WaylandBackend>(
          resolveWaylandOptions(std::move(wayland_options)))) {}

HybridGamescopeBackend::HybridGamescopeBackend(
    std::unique_ptr<SurfaceBackend> main_backend,
    std::unique_ptr<SurfaceBackend> guide_backend)
    : main_backend_(std::move(main_backend)),
      guide_backend_(std::move(guide_backend)) {}

bool HybridGamescopeBackend::initialize() {
  if (main_backend_ == nullptr || guide_backend_ == nullptr) {
    return false;
  }
  if (!main_backend_->initialize()) {
    return false;
  }
  if (!guide_backend_->initialize()) {
    return false;
  }
  return true;
}

bool HybridGamescopeBackend::createView(ViewId id, SurfaceRole role) {
  if (id == kMainViewId && role == SurfaceRole::kMain) {
    return main_backend_ != nullptr && main_backend_->createView(id, role);
  }
  if (id == kGuideViewId && role == SurfaceRole::kGuide) {
    return guide_backend_ != nullptr && guide_backend_->createView(id, role);
  }
  return false;
}

bool HybridGamescopeBackend::makeCurrent(ViewId id) {
  SurfaceBackend* target = backendForView(id);
  if (target == nullptr) {
    return false;
  }
  switchAwayFrom(target);
  if (!target->makeCurrent(id)) {
    active_backend_ = nullptr;
    return false;
  }
  active_backend_ = target;
  return true;
}

bool HybridGamescopeBackend::makeResourceCurrent() {
  SurfaceBackend* target =
      main_backend_ != nullptr ? main_backend_.get() : guide_backend_.get();
  if (target == nullptr) {
    return false;
  }
  switchAwayFrom(target);
  if (!target->makeResourceCurrent()) {
    active_backend_ = nullptr;
    return false;
  }
  active_backend_ = target;
  return true;
}

bool HybridGamescopeBackend::clearCurrent() {
  bool ok = true;
  if (active_backend_ != nullptr) {
    ok = active_backend_->clearCurrent();
    active_backend_ = nullptr;
    return ok;
  }
  if (main_backend_ != nullptr) {
    ok = main_backend_->clearCurrent() && ok;
  }
  if (guide_backend_ != nullptr) {
    ok = guide_backend_->clearCurrent() && ok;
  }
  return ok;
}

bool HybridGamescopeBackend::present(ViewId id) {
  SurfaceBackend* target = backendForView(id);
  return target != nullptr && target->present(id);
}

void HybridGamescopeBackend::setVisible(ViewId id, SurfaceMode mode) {
  SurfaceBackend* target = backendForView(id);
  if (target != nullptr) {
    target->setVisible(id, mode);
  }
}

SurfaceSize HybridGamescopeBackend::size(ViewId id) const {
  const SurfaceBackend* target = backendForView(id);
  return target != nullptr ? target->size(id) : SurfaceSize{};
}

bool HybridGamescopeBackend::aboveApplicationsOnly() const { return true; }

std::vector<int> HybridGamescopeBackend::pollFds() const {
  std::vector<int> fds;
  if (main_backend_ != nullptr) {
    auto main_fds = main_backend_->pollFds();
    fds.insert(fds.end(), main_fds.begin(), main_fds.end());
  }
  if (guide_backend_ != nullptr) {
    auto guide_fds = guide_backend_->pollFds();
    fds.insert(fds.end(), guide_fds.begin(), guide_fds.end());
  }
  return fds;
}

void HybridGamescopeBackend::dispatchEvents() {
  if (main_backend_ != nullptr) {
    main_backend_->dispatchEvents();
  }
  if (guide_backend_ != nullptr) {
    guide_backend_->dispatchEvents();
  }
}

void* HybridGamescopeBackend::resolveGlProc(const char* name) const {
  if (active_backend_ != nullptr) {
    return active_backend_->resolveGlProc(name);
  }
  if (main_backend_ != nullptr) {
    return main_backend_->resolveGlProc(name);
  }
  if (guide_backend_ != nullptr) {
    return guide_backend_->resolveGlProc(name);
  }
  return nullptr;
}

SurfaceBackend* HybridGamescopeBackend::backendForView(
    ViewId id) const noexcept {
  if (id == kMainViewId) {
    return main_backend_.get();
  }
  if (id == kGuideViewId) {
    return guide_backend_.get();
  }
  return nullptr;
}

void HybridGamescopeBackend::switchAwayFrom(SurfaceBackend* target) {
  if (active_backend_ != nullptr && active_backend_ != target) {
    active_backend_->clearCurrent();
    active_backend_ = nullptr;
  }
}

}  // namespace switch_launcher::embedder
