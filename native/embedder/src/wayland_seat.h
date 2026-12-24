#pragma once

// The input devices of the Wayland seat.

#include <cstdint>
#include <memory>
#include <optional>
#include <vector>

#include "input_router.h"
#include "keyboard.h"

struct wl_array;
struct wl_compositor;
struct wl_cursor_theme;
struct wl_keyboard;
struct wl_pointer;
struct wl_seat;
struct wl_shm;
struct wl_surface;
struct wl_touch;

namespace switch_launcher::embedder {

// What the seat needs from the backend, and where its input goes.
class WaylandSeatOwner {
 public:
  // The view of a surface, if it is one of ours.
  virtual std::optional<ViewId> viewOf(wl_surface* surface) const = 0;
  virtual void keyboardInput(const KeyboardInput& input) = 0;
  virtual void pointerEvents(
      const std::vector<NormalizedPointerEvent>& events) = 0;
  // Physical pixels per surface coordinate of a view.
  virtual double scaleOf(ViewId id) const = 0;
  // What a cursor image is made of; either may be null.
  virtual wl_compositor* compositor() const = 0;
  virtual wl_shm* shm() const = 0;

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

// What the pointer and the touch screen share: gestures are tracked together.
struct SeatPointers {
  WaylandSeatOwner& owner;
  InputRouter router{};

  void send(const std::vector<NormalizedPointerEvent>& events) {
    if (!events.empty()) {
      owner.pointerEvents(events);
    }
  }
};

// The arrow shown over our surfaces. A client must set a cursor on each entry,
// or the previous one stays.
class WaylandCursor {
 public:
  explicit WaylandCursor(const WaylandSeatOwner& owner) : owner_(owner) {}
  ~WaylandCursor();

  WaylandCursor(const WaylandCursor&) = delete;
  WaylandCursor& operator=(const WaylandCursor&) = delete;

  void show(wl_pointer* pointer, uint32_t serial, int scale);

 private:
  const WaylandSeatOwner& owner_;
  wl_surface* surface_ = nullptr;
  wl_cursor_theme* theme_ = nullptr;
  int theme_scale_ = 0;
};

// The mouse or touchpad, while the seat has one.
class WaylandPointer {
 public:
  WaylandPointer(wl_pointer* proxy, SeatPointers& seat);
  ~WaylandPointer();

  WaylandPointer(const WaylandPointer&) = delete;
  WaylandPointer& operator=(const WaylandPointer&) = delete;

 private:
  static void onEnter(void* data,
                      wl_pointer* pointer,
                      uint32_t serial,
                      wl_surface* surface,
                      int32_t x,
                      int32_t y);
  static void onLeave(void* data,
                      wl_pointer* pointer,
                      uint32_t serial,
                      wl_surface* surface);
  static void onMotion(
      void* data, wl_pointer* pointer, uint32_t time, int32_t x, int32_t y);
  static void onButton(void* data,
                       wl_pointer* pointer,
                       uint32_t serial,
                       uint32_t time,
                       uint32_t button,
                       uint32_t state);
  static void onAxis(void* data,
                     wl_pointer* pointer,
                     uint32_t time,
                     uint32_t axis,
                     int32_t value);

  wl_pointer* proxy_;
  SeatPointers& seat_;
  WaylandCursor cursor_;
};

// The touch screen, while the seat has one.
class WaylandTouch {
 public:
  WaylandTouch(wl_touch* proxy, SeatPointers& seat);
  ~WaylandTouch();

  WaylandTouch(const WaylandTouch&) = delete;
  WaylandTouch& operator=(const WaylandTouch&) = delete;

 private:
  static void onDown(void* data,
                     wl_touch* touch,
                     uint32_t serial,
                     uint32_t time,
                     wl_surface* surface,
                     int32_t id,
                     int32_t x,
                     int32_t y);
  static void onUp(void* data,
                   wl_touch* touch,
                   uint32_t serial,
                   uint32_t time,
                   int32_t id);
  static void onMotion(void* data,
                       wl_touch* touch,
                       uint32_t time,
                       int32_t id,
                       int32_t x,
                       int32_t y);
  static void onCancel(void* data, wl_touch* touch);

  wl_touch* proxy_;
  SeatPointers& seat_;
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

  // The view was hidden or lost its surface: its gestures are cancelled.
  void cancelGestures(ViewId id);
  // Its surface is destroyed: its keys are released too.
  void surfaceDestroyed(ViewId id);

 private:
  static void onCapabilities(void* data, wl_seat* seat, uint32_t capabilities);
  static void onName(void* data, wl_seat* seat, const char* name);

  wl_seat* seat_;
  WaylandSeatOwner& owner_;
  SeatPointers pointers_;
  std::optional<WaylandKeyboard> keyboard_;
  std::optional<WaylandPointer> pointer_;
  std::optional<WaylandTouch> touch_;
};

}  // namespace switch_launcher::embedder
