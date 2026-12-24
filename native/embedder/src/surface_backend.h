#pragma once

#include <functional>
#include <optional>
#include <vector>

#include "keyboard.h"
#include "termination.h"
#include "view_state.h"

namespace switch_launcher::embedder {

struct NormalizedPointerEvent;
using PointerEventHandler =
    std::function<void(const std::vector<NormalizedPointerEvent>&)>;

// A view got a new size, or may now be presented: it needs its metrics sent
// and a frame.
using ViewChangedHandler = std::function<void(ViewId)>;

using KeyboardHandler = std::function<void(const KeyboardInput&)>;

// The main window was closed, or the display server is gone.
using StopHandler = std::function<void(StopReason)>;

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
  // Around each wait of the event loop on pollFds(): see EventLoop::addSource.
  virtual void prepareEvents() {}
  virtual void dispatchEvents(bool readable) = 0;
  // Refresh rate of the screen shown on, in Hz. 0 if unknown.
  virtual double refreshRate() const { return 0.0; }
  // Whether a view on screen awaits a frame callback from the compositor, each
  // one reported to the handler. Without them, a timer alone paces.
  virtual bool frameCallbackPending() const { return false; }
  virtual void setFrameDoneHandler(std::function<void()> handler) {
    (void)handler;
  }
  // Called when the screen, its mode or its refresh rate may have changed.
  virtual void setDisplayChangedHandler(std::function<void()> handler) {
    (void)handler;
  }
  virtual void* resolveGlProc(const char* name) const = 0;
  virtual void setPointerEventHandler(PointerEventHandler /*handler*/) {}
  virtual void setViewChangedHandler(ViewChangedHandler /*handler*/) {}
  virtual void setStopHandler(StopHandler /*handler*/) {}
  virtual void setKeyboardHandler(KeyboardHandler /*handler*/) {}
};

}  // namespace switch_launcher::embedder
