#pragma once

#include <functional>

struct wl_display;

namespace switch_launcher::embedder {

// The reading side of a Wayland connection, around the waits of the event loop.
// Once the compositor is gone it stops touching the connection and says so,
// once.
class WaylandConnection {
 public:
  enum class State {
    kIdle,
    kReading,  // between prepare() and dispatch()
    kLost,
  };

  void attach(wl_display* display) noexcept;
  void setLostHandler(std::function<void()> handler) {
    lost_handler_ = std::move(handler);
  }
  void prepare();
  void dispatch(bool readable);
  State state() const noexcept { return state_; }

 private:
  void lose();
  bool dispatchPending();

  wl_display* display_ = nullptr;
  State state_ = State::kIdle;
  std::function<void()> lost_handler_;
};

}  // namespace switch_launcher::embedder
