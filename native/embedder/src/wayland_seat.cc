#include "wayland_seat.h"

#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>

#include <cstring>
#include <iostream>
#include <string_view>

namespace switch_launcher::embedder {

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
    : seat_(seat), owner_(owner) {
  static constexpr wl_seat_listener kListener = {
      .capabilities = &WaylandSeat::onCapabilities,
      .name = &WaylandSeat::onName,
  };
  wl_seat_add_listener(seat_, &kListener, this);
}

WaylandSeat::~WaylandSeat() {
  keyboard_.reset();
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
}

void WaylandSeat::onName(void*, wl_seat*, const char*) {}

}  // namespace switch_launcher::embedder
