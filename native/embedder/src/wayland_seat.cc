#include "wayland_seat.h"

#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include <wayland-cursor.h>

#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string_view>

#include "event_loop.h"

namespace switch_launcher::embedder {
namespace {

// linux/input-event-codes.h
constexpr uint32_t kBtnLeft = 0x110;
constexpr uint32_t kBtnRight = 0x111;
constexpr uint32_t kBtnMiddle = 0x112;

int64_t fromMillis(uint32_t time) { return static_cast<int64_t>(time) * 1000; }

// For the events the compositor gives no time for.
int64_t nowUs() {
  return static_cast<int64_t>(EventLoop::monotonicNowNs() / 1000);
}

}  // namespace

WaylandCursor::~WaylandCursor() {
  if (surface_ != nullptr) {
    wl_surface_destroy(surface_);
  }
  if (theme_ != nullptr) {
    wl_cursor_theme_destroy(theme_);
  }
}

void WaylandCursor::show(wl_pointer* pointer, uint32_t serial, int scale) {
  wl_compositor* compositor = owner_.compositor();
  wl_shm* shm = owner_.shm();
  if (compositor == nullptr || shm == nullptr) {
    return;
  }
  if (surface_ == nullptr) {
    surface_ = wl_compositor_create_surface(compositor);
  }
  if (theme_ == nullptr || theme_scale_ != scale) {
    if (theme_ != nullptr) {
      wl_cursor_theme_destroy(theme_);
    }
    const char* size_text = std::getenv("XCURSOR_SIZE");
    const int size = size_text != nullptr ? std::atoi(size_text) : 0;
    theme_ = wl_cursor_theme_load(std::getenv("XCURSOR_THEME"),
                                  (size > 0 ? size : 24) * scale, shm);
    theme_scale_ = scale;
  }
  if (theme_ == nullptr || surface_ == nullptr) {
    return;
  }
  wl_cursor* cursor = wl_cursor_theme_get_cursor(theme_, "left_ptr");
  if (cursor == nullptr) {
    cursor = wl_cursor_theme_get_cursor(theme_, "default");
  }
  if (cursor == nullptr || cursor->image_count == 0) {
    return;
  }
  wl_cursor_image* image = cursor->images[0];
  // A theme without this size gives another one, whose sides the scale may not
  // divide: a protocol error.
  const int applied = image->width % scale == 0 && image->height % scale == 0
                          ? scale
                          : 1;
  wl_surface_set_buffer_scale(surface_, applied);
  wl_surface_attach(surface_, wl_cursor_image_get_buffer(image), 0, 0);
  wl_surface_damage(surface_, 0, 0, static_cast<int32_t>(image->width),
                    static_cast<int32_t>(image->height));
  wl_surface_commit(surface_);
  wl_pointer_set_cursor(pointer, serial, surface_,
                        static_cast<int32_t>(image->hotspot_x) / applied,
                        static_cast<int32_t>(image->hotspot_y) / applied);
}

WaylandPointer::WaylandPointer(wl_pointer* proxy, SeatPointers& seat)
    : proxy_(proxy), seat_(seat), cursor_(seat.owner) {
  // Filled by name: newer headers add events that version 5 never sends.
  static const wl_pointer_listener kListener = [] {
    wl_pointer_listener listener{};
    listener.enter = &WaylandPointer::onEnter;
    listener.leave = &WaylandPointer::onLeave;
    listener.motion = &WaylandPointer::onMotion;
    listener.button = &WaylandPointer::onButton;
    listener.axis = &WaylandPointer::onAxis;
    listener.frame = [](void*, wl_pointer*) {};
    listener.axis_source = [](void*, wl_pointer*, uint32_t) {};
    listener.axis_stop = [](void*, wl_pointer*, uint32_t, uint32_t) {};
    listener.axis_discrete = [](void*, wl_pointer*, uint32_t, int32_t) {};
    return listener;
  }();
  wl_pointer_add_listener(proxy_, &kListener, this);
}

WaylandPointer::~WaylandPointer() {
  if (wl_pointer_get_version(proxy_) >= WL_POINTER_RELEASE_SINCE_VERSION) {
    wl_pointer_release(proxy_);
  } else {
    wl_pointer_destroy(proxy_);
  }
}

void WaylandPointer::onEnter(void* data,
                             wl_pointer* pointer,
                             uint32_t serial,
                             wl_surface* surface,
                             int32_t x,
                             int32_t y) {
  auto* self = static_cast<WaylandPointer*>(data);
  const auto view = self->seat_.owner.viewOf(surface);
  if (!view) {
    return;
  }
  const double scale = self->seat_.owner.scaleOf(*view);
  self->cursor_.show(pointer, serial, static_cast<int>(scale));
  self->seat_.send(self->seat_.router.pointerEnter(
      *view, wl_fixed_to_double(x) * scale, wl_fixed_to_double(y) * scale,
      nowUs()));
}

void WaylandPointer::onLeave(void* data,
                             wl_pointer*,
                             uint32_t,
                             wl_surface*) {
  auto* self = static_cast<WaylandPointer*>(data);
  self->seat_.send(self->seat_.router.pointerLeave(nowUs()));
}

void WaylandPointer::onMotion(
    void* data, wl_pointer*, uint32_t time, int32_t x, int32_t y) {
  auto* self = static_cast<WaylandPointer*>(data);
  const auto view = self->seat_.router.mouseView();
  if (!view) {
    return;
  }
  const double scale = self->seat_.owner.scaleOf(*view);
  self->seat_.send(self->seat_.router.pointerMotion(
      *view, wl_fixed_to_double(x) * scale, wl_fixed_to_double(y) * scale,
      fromMillis(time)));
}

void WaylandPointer::onButton(void* data,
                              wl_pointer*,
                              uint32_t,
                              uint32_t time,
                              uint32_t button,
                              uint32_t state) {
  auto* self = static_cast<WaylandPointer*>(data);
  int64_t mask = 0;
  switch (button) {
    case kBtnLeft:
      mask = kPointerButtonPrimary;
      break;
    case kBtnRight:
      mask = kPointerButtonSecondary;
      break;
    case kBtnMiddle:
      mask = kPointerButtonMiddle;
      break;
    default:
      return;
  }
  self->seat_.send(self->seat_.router.pointerButton(
      mask, state == WL_POINTER_BUTTON_STATE_PRESSED, fromMillis(time)));
}

void WaylandPointer::onAxis(
    void* data, wl_pointer*, uint32_t time, uint32_t axis, int32_t value) {
  auto* self = static_cast<WaylandPointer*>(data);
  const auto view = self->seat_.router.mouseView();
  if (!view) {
    return;
  }
  // As on Flutter desktop: 10 units are one step of 53 px.
  const double delta = wl_fixed_to_double(value) / 10.0 * 53.0 *
                       self->seat_.owner.scaleOf(*view);
  const bool vertical = axis == WL_POINTER_AXIS_VERTICAL_SCROLL;
  self->seat_.send(self->seat_.router.pointerScroll(
      vertical ? 0.0 : delta, vertical ? delta : 0.0, fromMillis(time)));
}

WaylandTouch::WaylandTouch(wl_touch* proxy, SeatPointers& seat)
    : proxy_(proxy), seat_(seat) {
  static const wl_touch_listener kListener = [] {
    wl_touch_listener listener{};
    listener.down = &WaylandTouch::onDown;
    listener.up = &WaylandTouch::onUp;
    listener.motion = &WaylandTouch::onMotion;
    listener.frame = [](void*, wl_touch*) {};
    listener.cancel = &WaylandTouch::onCancel;
    return listener;
  }();
  wl_touch_add_listener(proxy_, &kListener, this);
}

WaylandTouch::~WaylandTouch() {
  if (wl_touch_get_version(proxy_) >= WL_TOUCH_RELEASE_SINCE_VERSION) {
    wl_touch_release(proxy_);
  } else {
    wl_touch_destroy(proxy_);
  }
}

void WaylandTouch::onDown(void* data,
                          wl_touch*,
                          uint32_t,
                          uint32_t time,
                          wl_surface* surface,
                          int32_t id,
                          int32_t x,
                          int32_t y) {
  auto* self = static_cast<WaylandTouch*>(data);
  const auto view = self->seat_.owner.viewOf(surface);
  if (!view) {
    return;
  }
  const double scale = self->seat_.owner.scaleOf(*view);
  self->seat_.send(self->seat_.router.touchDown(
      *view, id, wl_fixed_to_double(x) * scale, wl_fixed_to_double(y) * scale,
      fromMillis(time)));
}

void WaylandTouch::onUp(
    void* data, wl_touch*, uint32_t, uint32_t time, int32_t id) {
  auto* self = static_cast<WaylandTouch*>(data);
  self->seat_.send(self->seat_.router.touchUp(id, fromMillis(time)));
}

void WaylandTouch::onMotion(void* data,
                            wl_touch*,
                            uint32_t time,
                            int32_t id,
                            int32_t x,
                            int32_t y) {
  auto* self = static_cast<WaylandTouch*>(data);
  const auto view = self->seat_.router.touchView(id);
  if (!view) {
    return;
  }
  const double scale = self->seat_.owner.scaleOf(*view);
  self->seat_.send(self->seat_.router.touchMove(
      id, wl_fixed_to_double(x) * scale, wl_fixed_to_double(y) * scale,
      fromMillis(time)));
}

void WaylandTouch::onCancel(void* data, wl_touch*) {
  auto* self = static_cast<WaylandTouch*>(data);
  self->seat_.send(self->seat_.router.touchCancelAll(nowUs()));
}

WaylandKeyboard::WaylandKeyboard(wl_keyboard* proxy, WaylandSeatOwner& owner)
    : proxy_(proxy), owner_(owner) {
  static constexpr wl_keyboard_listener kListener = {
      .keymap = &WaylandKeyboard::onKeymap,
      .enter = &WaylandKeyboard::onEnter,
      .leave = &WaylandKeyboard::onLeave,
      .key = &WaylandKeyboard::onKey,
      .modifiers = &WaylandKeyboard::onModifiers,
      .repeat_info = &WaylandKeyboard::onRepeatInfo,
  };
  wl_keyboard_add_listener(proxy_, &kListener, this);
}

WaylandKeyboard::~WaylandKeyboard() {
  if (wl_keyboard_get_version(proxy_) >= WL_KEYBOARD_RELEASE_SINCE_VERSION) {
    wl_keyboard_release(proxy_);
  } else {
    wl_keyboard_destroy(proxy_);
  }
}

void WaylandKeyboard::onKeymap(void* data,
                               wl_keyboard*,
                               uint32_t format,
                               int32_t fd,
                               uint32_t size) {
  auto* self = static_cast<WaylandKeyboard*>(data);
  self->layout_.reset();
  if (format == WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1 && size > 0) {
    void* map = mmap(nullptr, size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (map != MAP_FAILED) {
      const auto* text = static_cast<const char*>(map);
      self->layout_ =
          XkbLayout::fromString(std::string_view(text, strnlen(text, size)));
      munmap(map, size);
    }
  }
  close(fd);
  if (!self->layout_) {
    std::cerr << "[embedder] unusable keymap: keys are ignored\n";
  }
}

// The keys already down are not reported as pressed: the launcher did not see
// them go down, and must not act on them.
void WaylandKeyboard::onEnter(
    void* data, wl_keyboard*, uint32_t, wl_surface* surface, wl_array*) {
  auto* self = static_cast<WaylandKeyboard*>(data);
  self->owner_.keyboardInput(
      KeyboardFocus{.view = self->owner_.viewOf(surface)});
}

void WaylandKeyboard::onLeave(void* data,
                              wl_keyboard*,
                              uint32_t,
                              wl_surface*) {
  static_cast<WaylandKeyboard*>(data)->owner_.keyboardInput(
      KeyboardFocus{.view = std::nullopt});
}

void WaylandKeyboard::onKey(void* data,
                            wl_keyboard*,
                            uint32_t,
                            uint32_t,
                            uint32_t key,
                            uint32_t state) {
  auto* self = static_cast<WaylandKeyboard*>(data);
  if (!self->layout_) {
    return;
  }
  const XkbLayout& layout = *self->layout_;
  if (state == WL_KEYBOARD_KEY_STATE_PRESSED) {
    self->owner_.keyboardInput(PressedKey{
        .evdev = key,
        .keysym = layout.keysym(key),
        .modifiers = layout.modifiers(),
        .repeat = layout.repeats(key) ? self->repeat_ : std::nullopt});
  } else {
    self->owner_.keyboardInput(
        ReleasedKey{.evdev = key, .modifiers = layout.modifiers()});
  }
}

void WaylandKeyboard::onModifiers(void* data,
                                  wl_keyboard*,
                                  uint32_t,
                                  uint32_t depressed,
                                  uint32_t latched,
                                  uint32_t locked,
                                  uint32_t group) {
  auto* self = static_cast<WaylandKeyboard*>(data);
  if (self->layout_) {
    self->layout_->updateModifiers(depressed, latched, locked, group);
  }
}

void WaylandKeyboard::onRepeatInfo(void* data,
                                   wl_keyboard*,
                                   int32_t rate,
                                   int32_t delay) {
  auto* self = static_cast<WaylandKeyboard*>(data);
  if (rate <= 0 || delay < 0) {
    self->repeat_.reset();
    return;
  }
  self->repeat_ = KeyRepeatRate{
      .delay_ns = static_cast<uint64_t>(delay) * 1'000'000ULL,
      .interval_ns = 1'000'000'000ULL / static_cast<uint64_t>(rate)};
}

WaylandSeat::WaylandSeat(wl_seat* seat, WaylandSeatOwner& owner)
    : seat_(seat), owner_(owner), pointers_{.owner = owner} {
  static constexpr wl_seat_listener kListener = {
      .capabilities = &WaylandSeat::onCapabilities,
      .name = &WaylandSeat::onName,
  };
  wl_seat_add_listener(seat_, &kListener, this);
}

WaylandSeat::~WaylandSeat() {
  keyboard_.reset();
  pointer_.reset();
  touch_.reset();
  if (wl_seat_get_version(seat_) >= WL_SEAT_RELEASE_SINCE_VERSION) {
    wl_seat_release(seat_);
  } else {
    wl_seat_destroy(seat_);
  }
}

void WaylandSeat::onCapabilities(void* data,
                                 wl_seat* seat,
                                 uint32_t capabilities) {
  auto* self = static_cast<WaylandSeat*>(data);
  const bool has_keyboard = (capabilities & WL_SEAT_CAPABILITY_KEYBOARD) != 0;
  if (has_keyboard && !self->keyboard_) {
    self->keyboard_.emplace(wl_seat_get_keyboard(seat), self->owner_);
  } else if (!has_keyboard && self->keyboard_) {
    self->keyboard_.reset();
    // No leave event follows: release what was held.
    self->owner_.keyboardInput(KeyboardFocus{.view = std::nullopt});
  }

  const bool has_pointer = (capabilities & WL_SEAT_CAPABILITY_POINTER) != 0;
  if (has_pointer && !self->pointer_) {
    self->pointer_.emplace(wl_seat_get_pointer(seat), self->pointers_);
  } else if (!has_pointer && self->pointer_) {
    self->pointer_.reset();
    self->pointers_.send(self->pointers_.router.pointerLeave(nowUs()));
  }

  const bool has_touch = (capabilities & WL_SEAT_CAPABILITY_TOUCH) != 0;
  if (has_touch && !self->touch_) {
    self->touch_.emplace(wl_seat_get_touch(seat), self->pointers_);
  } else if (!has_touch && self->touch_) {
    self->touch_.reset();
    self->pointers_.send(self->pointers_.router.touchCancelAll(nowUs()));
  }
}

void WaylandSeat::cancelGestures(ViewId id) {
  pointers_.send(pointers_.router.cancelView(id, nowUs()));
}

void WaylandSeat::surfaceDestroyed(ViewId id) {
  cancelGestures(id);
  // The compositor sends no leave for a destroyed surface.
  owner_.keyboardInput(KeyboardViewGone{.view = id});
}

void WaylandSeat::onName(void*, wl_seat*, const char*) {}

}  // namespace switch_launcher::embedder
