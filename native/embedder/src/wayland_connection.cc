#include "wayland_connection.h"

#include <wayland-client.h>

#include <cerrno>
#include <cstring>
#include <iostream>

namespace switch_launcher::embedder {

void WaylandConnection::attach(wl_display* display) noexcept {
  display_ = display;
  state_ = State::kIdle;
}

// Mesa reads the same connection from the raster thread, and may queue our
// events while the loop sleeps on the fd. Announcing the read before the wait
// makes it wait for ours, so that nothing stays queued unseen.
void WaylandConnection::prepare() {
  if (display_ == nullptr || state_ != State::kIdle) {
    return;
  }
  while (wl_display_prepare_read(display_) != 0) {
    // On a broken connection the queue stays full: stop rather than spin.
    if (!dispatchPending()) {
      return;
    }
  }
  // If it fails, the read that follows says why: the compositor may have sent
  // a protocol error before it hung up.
  wl_display_flush(display_);
  state_ = State::kReading;
}

void WaylandConnection::dispatch(bool readable) {
  if (state_ != State::kReading) {
    return;
  }
  state_ = State::kIdle;
  if (!readable) {
    wl_display_cancel_read(display_);
  } else if (wl_display_read_events(display_) < 0) {
    lose();
    return;
  }
  dispatchPending();
}

bool WaylandConnection::dispatchPending() {
  if (wl_display_dispatch_pending(display_) >= 0) {
    return true;
  }
  lose();
  return false;
}

void WaylandConnection::lose() {
  const int error = wl_display_get_error(display_);
  std::cerr << "[embedder] wayland connection broken: "
            << std::strerror(error != 0 ? error : errno) << '\n';
  state_ = State::kLost;
  if (lost_handler_) {
    lost_handler_();
  }
}

}  // namespace switch_launcher::embedder
