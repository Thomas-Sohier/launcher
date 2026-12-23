#pragma once

#include <cstdint>
#include <functional>
#include <unordered_map>
#include <vector>

namespace switch_launcher::embedder {

struct NormalizedPointerEvent;
using PointerEventHandler =
    std::function<void(const std::vector<NormalizedPointerEvent>&)>;

using ViewId = int64_t;

inline constexpr ViewId kMainViewId = 0;
inline constexpr ViewId kGuideViewId = 1;

enum class SurfaceRole {
  kMain,
  kGuide,
};

enum class SurfaceMode {
  kHidden,
  kInteractive,
  kNotice,
};

struct SurfaceSize {
  int width = 0;
  int height = 0;
  double pixel_ratio = 1.0;

  bool isValid() const noexcept { return width > 0 && height > 0; }

  int physicalWidth() const noexcept {
    return width > 0 ? static_cast<int>(width * pixel_ratio + 0.5) : 0;
  }

  int physicalHeight() const noexcept {
    return height > 0 ? static_cast<int>(height * pixel_ratio + 0.5) : 0;
  }

  bool operator==(const SurfaceSize&) const = default;
};

struct SurfaceState {
  ViewId id = kMainViewId;
  SurfaceRole role = SurfaceRole::kMain;
  SurfaceMode mode = SurfaceMode::kHidden;
  SurfaceSize size{};
  bool configured = false;
  bool first_frame_received = false;
  bool mapped = false;

  bool operator==(const SurfaceState&) const = default;
};

// Pure, platform-independent state machine tracking surface visibility, notice
// mode, configure status, and whether presenting a frame is allowed.
class SurfaceViewTracker {
 public:
  explicit SurfaceViewTracker(bool above_applications_only = false) noexcept
      : above_applications_only_(above_applications_only) {}

  bool registerView(ViewId id,
                    SurfaceRole role,
                    SurfaceSize initial_size = {}) {
    if (states_.contains(id)) {
      return false;
    }
    SurfaceState s;
    s.id = id;
    s.role = role;
    s.mode = role == SurfaceRole::kMain ? SurfaceMode::kInteractive
                                        : SurfaceMode::kHidden;
    if (initial_size.isValid()) {
      s.size = normalizeSize(initial_size, 1.0);
    } else if (initial_size.pixel_ratio > 0.0) {
      s.size.pixel_ratio = initial_size.pixel_ratio;
    }
    states_.emplace(id, s);
    return true;
  }

  bool removeView(ViewId id) { return states_.erase(id) > 0; }

  bool hasView(ViewId id) const noexcept { return states_.contains(id); }

  const SurfaceState* find(ViewId id) const noexcept {
    const auto it = states_.find(id);
    return it == states_.end() ? nullptr : &it->second;
  }

  SurfaceState state(ViewId id) const noexcept {
    const auto* s = find(id);
    return s != nullptr ? *s : SurfaceState{.id = id};
  }

  bool aboveApplicationsOnly() const noexcept {
    return above_applications_only_;
  }

  void setAboveApplicationsOnly(bool value) noexcept {
    above_applications_only_ = value;
  }

  SurfaceMode mode(ViewId id) const noexcept {
    const auto* s = find(id);
    return s != nullptr ? s->mode : SurfaceMode::kHidden;
  }

  bool isVisible(ViewId id) const noexcept {
    return mode(id) != SurfaceMode::kHidden;
  }

  bool isInteractive(ViewId id) const noexcept {
    return mode(id) == SurfaceMode::kInteractive;
  }

  bool isNotice(ViewId id) const noexcept {
    return mode(id) == SurfaceMode::kNotice;
  }

  bool isConfigured(ViewId id) const noexcept {
    const auto* s = find(id);
    return s != nullptr && s->configured;
  }

  bool isMapped(ViewId id) const noexcept {
    const auto* s = find(id);
    return s != nullptr && s->mapped;
  }

  bool shouldPresent(ViewId id) const noexcept {
    const auto* s = find(id);
    if (s == nullptr) {
      return false;
    }
    return s->mode != SurfaceMode::kHidden && s->configured &&
           s->size.isValid();
  }

  SurfaceSize size(ViewId id) const noexcept {
    const auto* s = find(id);
    return s != nullptr ? s->size : SurfaceSize{};
  }

  bool setSize(ViewId id, SurfaceSize new_size) {
    auto it = states_.find(id);
    if (it == states_.end() || !new_size.isValid()) {
      return false;
    }
    const SurfaceSize normalized =
        normalizeSize(new_size, it->second.size.pixel_ratio);
    if (it->second.size == normalized) {
      return false;
    }
    it->second.size = normalized;
    recomputeMapped(it->second);
    return true;
  }

  bool setPixelRatio(ViewId id, double pixel_ratio) {
    auto it = states_.find(id);
    if (it == states_.end() || pixel_ratio <= 0.0 ||
        it->second.size.pixel_ratio == pixel_ratio) {
      return false;
    }
    it->second.size.pixel_ratio = pixel_ratio;
    return true;
  }

  bool setConfigured(ViewId id, SurfaceSize configured_size = {}) {
    auto it = states_.find(id);
    if (it == states_.end()) {
      return false;
    }
    const bool was_configured = it->second.configured;
    const SurfaceSize old_size = it->second.size;
    it->second.configured = true;
    if (configured_size.isValid()) {
      it->second.size =
          normalizeSize(configured_size, it->second.size.pixel_ratio);
    }
    recomputeMapped(it->second);
    return !was_configured || old_size != it->second.size;
  }

  // Records that a frame was rendered for `id`. Returns true if this caused
  // the surface to transition from unmapped to mapped.
  bool markFirstFrame(ViewId id) {
    auto it = states_.find(id);
    if (it == states_.end()) {
      return false;
    }
    const bool was_mapped = it->second.mapped;
    it->second.first_frame_received = true;
    recomputeMapped(it->second);
    return !was_mapped && it->second.mapped;
  }

  bool setMode(ViewId id, SurfaceMode new_mode) {
    auto it = states_.find(id);
    if (it == states_.end()) {
      return false;
    }
    const bool changed = it->second.mode != new_mode;
    it->second.mode = new_mode;
    recomputeMapped(it->second);
    return changed;
  }

 private:
  static SurfaceSize normalizeSize(SurfaceSize s, double fallback_ratio) {
    if (s.pixel_ratio <= 0.0) {
      s.pixel_ratio = fallback_ratio > 0.0 ? fallback_ratio : 1.0;
    }
    return s;
  }

  static void recomputeMapped(SurfaceState& s) noexcept {
    if (s.mode == SurfaceMode::kHidden || !s.configured || !s.size.isValid()) {
      s.mapped = false;
      return;
    }
    // Secondary (Guide) surfaces must never be exposed before Flutter renders
    // the first frame, mirroring guide_window.cc.
    if (s.role == SurfaceRole::kGuide && !s.first_frame_received) {
      s.mapped = false;
      return;
    }
    s.mapped = true;
  }

  bool above_applications_only_ = false;
  std::unordered_map<ViewId, SurfaceState> states_;
};

using ResizeHandler = std::function<void(ViewId, SurfaceSize)>;

// Abstract EGL surface backend consumed by EngineHost and Embedder backends.
class SurfaceBackend {
 public:
  virtual ~SurfaceBackend() = default;

  virtual bool initialize() = 0;
  virtual bool createView(ViewId id, SurfaceRole role) = 0;

  virtual bool makeCurrent(ViewId id) = 0;
  virtual bool makeResourceCurrent() = 0;
  virtual bool clearCurrent() = 0;
  virtual bool present(ViewId id) = 0;

  virtual void setVisible(ViewId id, SurfaceMode mode) = 0;
  virtual SurfaceSize size(ViewId id) const = 0;
  virtual bool aboveApplicationsOnly() const = 0;

  virtual std::vector<int> pollFds() const = 0;
  virtual void dispatchEvents() = 0;
  virtual void* resolveGlProc(const char* name) const = 0;
  virtual void setPointerEventHandler(PointerEventHandler /*handler*/) {}
  virtual void setResizeHandler(ResizeHandler /*handler*/) {}
};

}  // namespace switch_launcher::embedder
