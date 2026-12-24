#pragma once

#include <functional>
#include <optional>
#include <vector>

#include "view_state.h"

namespace switch_launcher::embedder {

struct NormalizedPointerEvent;
using PointerEventHandler =
    std::function<void(const std::vector<NormalizedPointerEvent>&)>;

using ResizeHandler = std::function<void(ViewId, SurfaceSize)>;

// Abstract EGL surface backend consumed by EngineHost. Unless noted, methods
// belong to the platform thread.
class SurfaceBackend {
 public:
  virtual ~SurfaceBackend() = default;

  virtual bool initialize() = 0;
  // False if the view already has a surface or cannot get one.
  virtual bool createView(ViewId id, SurfaceRole role) = 0;
  // Empty if the view has no surface.
  virtual std::optional<ViewState> view(ViewId id) const = 0;
  virtual void setVisible(ViewId id, SurfaceMode mode) = 0;

  // Raster thread. Makes the render context current on the main view.
  virtual bool makeCurrent() = 0;
  // Resource thread.
  virtual bool makeResourceCurrent() = 0;
  virtual bool clearCurrent() = 0;
  // Raster thread. Runs `draw` (may be empty) with the view's surface current
  // and swaps. A view that may not be presented is skipped; that is a success.
  virtual bool presentFrame(ViewId id, const std::function<void()>& draw) = 0;

  virtual std::vector<int> pollFds() const = 0;
  virtual void dispatchEvents() = 0;
  virtual void* resolveGlProc(const char* name) const = 0;
  virtual void setPointerEventHandler(PointerEventHandler /*handler*/) {}
  virtual void setResizeHandler(ResizeHandler /*handler*/) {}
};

}  // namespace switch_launcher::embedder
