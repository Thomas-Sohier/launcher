#pragma once

// The input devices of the Wayland seat.

#include <cstdint>
#include <memory>
#include <optional>

#include "keyboard.h"

struct wl_array;
struct wl_keyboard;
struct wl_seat;
struct wl_surface;

namespace switch_launcher::embedder {

// What the seat needs from the backend, and where its input goes.
class WaylandSeatOwner {
 public:
  // The view of a surface, if it is one of ours.
  virtual std::optional<ViewId> viewOf(wl_surface* surface) const = 0;
  virtual void keyboardInput(const KeyboardInput& input) = 0;

 protected:
  ~WaylandSeatOwner() = default;
};

// The keyboard, while the seat has one.
class WaylandKeyboard {
 public:
  WaylandKeyboard(wl_keyboard* proxy, WaylandSeatOwner& owner);
  ~WaylandKeyboard();

  WaylandKeyboard(const WaylandKeyboard&) = delete;
  WaylandKeyboard& operator=(const WaylandKeyboard&) = delete;

 private:
  static void onKeymap(void* data,
                       wl_keyboard* keyboard,
                       uint32_t format,
                       int32_t fd,
                       uint32_t size);
  static void onEnter(void* data,
                      wl_keyboard* keyboard,
                      uint32_t serial,
                      wl_surface* surface,
                      wl_array* keys);
  static void onLeave(void* data,
                      wl_keyboard* keyboard,
                      uint32_t serial,
                      wl_surface* surface);
  static void onKey(void* data,
                    wl_keyboard* keyboard,
                    uint32_t serial,
                    uint32_t time,
                    uint32_t key,
                    uint32_t state);
  static void onModifiers(void* data,
                          wl_keyboard* keyboard,
                          uint32_t serial,
                          uint32_t depressed,
                          uint32_t latched,
                          uint32_t locked,
                          uint32_t group);
  static void onRepeatInfo(void* data,
                           wl_keyboard* keyboard,
                           int32_t rate,
                           int32_t delay);

  wl_keyboard* proxy_;
  WaylandSeatOwner& owner_;
  // Null until the compositor has sent a usable keymap.
  std::unique_ptr<XkbLayout> layout_;
  // Empty if the compositor asks for no repetition.
  std::optional<KeyRepeatRate> repeat_;
};

// Binds the devices the seat announces, and drops those it loses.
class WaylandSeat {
 public:
  // Every event up to this version has a listener.
  static constexpr uint32_t kMaxVersion = 5;

  // Takes the proxy.
  WaylandSeat(wl_seat* seat, WaylandSeatOwner& owner);
  ~WaylandSeat();

  WaylandSeat(const WaylandSeat&) = delete;
  WaylandSeat& operator=(const WaylandSeat&) = delete;

 private:
  static void onCapabilities(void* data, wl_seat* seat, uint32_t capabilities);
  static void onName(void* data, wl_seat* seat, const char* name);

  wl_seat* seat_;
  WaylandSeatOwner& owner_;
  std::optional<WaylandKeyboard> keyboard_;
};

}  // namespace switch_launcher::embedder
