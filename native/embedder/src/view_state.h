#pragma once

#include <cstdint>
#include <mutex>
#include <optional>
#include <unordered_map>

namespace switch_launcher::embedder {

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

// Where a surface stands with the display server. X11 has no handshake: its
// surfaces are born kConfigured and stay there.
enum class Handshake {
  kUnconfigured,  // nothing may be presented before a configure
  kConfigured,    // may be presented, no buffer attached yet
  kMapped,        // a buffer is attached
  kUnmapping,     // unmap sent: a configure received now is a stale one
  kClosed,        // closed by the compositor
};

// The state of a view that has a surface. Every mode goes with every
// handshake: what the app asks for and what the server allows are independent.
struct ViewState {
  SurfaceMode mode = SurfaceMode::kHidden;
  Handshake handshake = Handshake::kUnconfigured;
  SurfaceSize size{};

  bool isVisible() const noexcept { return mode != SurfaceMode::kHidden; }

  bool awaitsConfigure() const noexcept {
    switch (handshake) {
      case Handshake::kUnconfigured:
      case Handshake::kUnmapping:
        return true;
      case Handshake::kConfigured:
      case Handshake::kMapped:
      case Handshake::kClosed:
        return false;
    }
    return false;
  }

  bool isPresentable() const noexcept {
    if (!isVisible() || !size.isValid()) {
      return false;
    }
    switch (handshake) {
      case Handshake::kConfigured:
      case Handshake::kMapped:
        return true;
      case Handshake::kUnconfigured:
      case Handshake::kUnmapping:
      case Handshake::kClosed:
        return false;
    }
    return false;
  }

  // Ignores an empty size and keeps the ratio when `next` has none. Returns
  // whether the size changed.
  bool resize(SurfaceSize next) noexcept {
    if (!next.isValid()) {
      return false;
    }
    if (next.pixel_ratio <= 0.0) {
      next.pixel_ratio = size.pixel_ratio;
    }
    if (next == size) {
      return false;
    }
    size = next;
    return true;
  }

  // A configure arrived. False if it must not be acknowledged.
  bool configure() noexcept {
    switch (handshake) {
      case Handshake::kUnconfigured:
        handshake = Handshake::kConfigured;
        return true;
      case Handshake::kConfigured:
      case Handshake::kMapped:
        return true;
      case Handshake::kUnmapping:
      case Handshake::kClosed:
        return false;
    }
    return false;
  }

  // A buffer was committed.
  void presented() noexcept {
    if (handshake == Handshake::kConfigured) {
      handshake = Handshake::kMapped;
    }
  }

  // Hides the view. True if a buffer is attached: the caller must then detach
  // it and report unmapAcknowledged() once the server has seen that. A surface
  // never mapped keeps its configure.
  bool hide() noexcept {
    mode = SurfaceMode::kHidden;
    if (handshake != Handshake::kMapped) {
      return false;
    }
    handshake = Handshake::kUnmapping;
    return true;
  }

  void unmapAcknowledged() noexcept {
    if (handshake == Handshake::kUnmapping) {
      handshake = Handshake::kUnconfigured;
    }
  }

  void close() noexcept {
    mode = SurfaceMode::kHidden;
    handshake = Handshake::kClosed;
  }
};

// The views of a backend with their surfaces: the only copy of both, shared by
// the platform thread and the raster thread. `mutex` guards `views` and all it
// holds; each backend says how long it keeps it.
template <typename Surface>
struct ViewStore {
  struct View {
    ViewState state{};
    Surface surface{};
  };

  // The caller holds `mutex`.
  View* find(ViewId id) {
    const auto it = views.find(id);
    return it == views.end() ? nullptr : &it->second;
  }

  // A copy, taken under the lock. Empty if the view has no surface.
  std::optional<ViewState> state(ViewId id) const {
    const std::lock_guard<std::mutex> lock(mutex);
    const auto it = views.find(id);
    if (it == views.end()) {
      return std::nullopt;
    }
    return it->second.state;
  }

  mutable std::mutex mutex;
  std::unordered_map<ViewId, View> views;
};

}  // namespace switch_launcher::embedder
