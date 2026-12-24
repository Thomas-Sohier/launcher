#pragma once

// The physical keyboard, from what a display server says to what Flutter is
// told. Free of Wayland, X11 and flutter_embedder.h.

#include <cstdint>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <string_view>
#include <variant>
#include <vector>

#include "view_state.h"

struct xkb_context;
struct xkb_keymap;
struct xkb_state;

namespace switch_launcher::embedder {

// The repetition this side has to make. A server that repeats by itself (X11)
// gives none.
struct KeyRepeatRate {
  uint64_t delay_ns = 0;
  uint64_t interval_ns = 0;

  bool operator==(const KeyRepeatRate&) const = default;
};

// ---- What a backend reports --------------------------------------------------

// Which view the server sends the keys to, if any of ours.
struct KeyboardFocus {
  std::optional<ViewId> view;
};

// The surface of a view was destroyed: the server says nothing more about it.
struct KeyboardViewGone {
  ViewId view = kMainViewId;
};

struct PressedKey {
  uint32_t evdev = 0;
  uint32_t keysym = 0;
  uint32_t modifiers = 0;  // GDK mask, before this event
  std::optional<KeyRepeatRate> repeat;
};

struct ReleasedKey {
  uint32_t evdev = 0;
  uint32_t modifiers = 0;
};

using KeyboardInput =
    std::variant<KeyboardFocus, KeyboardViewGone, PressedKey, ReleasedKey>;

// ---- What Flutter is told ----------------------------------------------------

enum class KeyPhase {
  kDown,
  kUp,
  kRepeat,
};

struct KeyEvent {
  KeyPhase phase = KeyPhase::kDown;
  uint64_t physical_key = 0;  // PhysicalKeyboardKey
  uint64_t logical_key = 0;   // LogicalKeyboardKey
  std::string character;      // UTF-8, empty on kUp
  bool synthesized = false;
  // For the flutter/keyevent message.
  uint32_t keysym = 0;
  uint32_t scan_code = 0;  // X keycode
  uint32_t codepoint = 0;
  uint32_t modifiers = 0;

  bool operator==(const KeyEvent&) const = default;
};

// The framework dispatches a key only once this message follows the key data.
std::string keyMessageJson(const KeyEvent& event);

// The states of flutter/lifecycle this embedder reports. The framework parks
// the keyboard focus of the app while it is inactive.
enum class AppLifecycle {
  kResumed,   // one of our views has the keyboard
  kInactive,  // none has
};

// What to tell the app, given what it was last told. Nothing until a first
// focus: without a keyboard the app must keep its default, resumed.
std::optional<AppLifecycle> lifecycleChange(std::optional<AppLifecycle> told,
                                            bool focused) noexcept;

// The GDK modifier mask of a core X modifier state.
uint32_t gdkModifiers(uint32_t x_state) noexcept;

// The keys held down, and their repetition. A key is down for Flutter from its
// press to its release, or to the loss of the keyboard focus.
class Keyboard {
 public:
  struct Output {
    std::vector<KeyEvent> events;
    // When to call tick().
    std::optional<uint64_t> wake_at_ns;
  };

  Output handle(const KeyboardInput& input, uint64_t now_ns);
  // Repeats the last key if it is due.
  Output tick(uint64_t now_ns);

  std::optional<ViewId> focusedView() const noexcept;

 private:
  struct HeldKey {
    uint64_t physical_key = 0;
    uint64_t logical_key = 0;
    uint32_t keysym = 0;
  };

  struct Repeating {
    uint32_t evdev = 0;
    uint64_t due_ns = 0;
    uint64_t interval_ns = 0;
  };

  struct Focused {
    ViewId view = kMainViewId;
    std::map<uint32_t, HeldKey> held{};  // by evdev code
    std::optional<Repeating> repeating{};
    uint32_t modifiers = 0;
  };

  Output on(const KeyboardFocus& focus, uint64_t now_ns);
  Output on(const KeyboardViewGone& gone, uint64_t now_ns);
  Output on(const PressedKey& press, uint64_t now_ns);
  Output on(const ReleasedKey& release, uint64_t now_ns);
  Output releaseAll();

  static KeyEvent event(KeyPhase phase,
                        uint32_t evdev,
                        const HeldKey& key,
                        uint32_t modifiers);

  // Empty while none of our views has the keyboard.
  std::optional<Focused> focused_;
};

// The keymap a Wayland compositor gives, with its modifiers.
class XkbLayout {
 public:
  // Null if the keymap does not compile.
  static std::unique_ptr<XkbLayout> fromString(std::string_view keymap);
  ~XkbLayout();

  XkbLayout(const XkbLayout&) = delete;
  XkbLayout& operator=(const XkbLayout&) = delete;

  void updateModifiers(uint32_t depressed,
                       uint32_t latched,
                       uint32_t locked,
                       uint32_t group);
  uint32_t keysym(uint32_t evdev) const;
  bool repeats(uint32_t evdev) const;
  uint32_t modifiers() const;  // GDK mask

 private:
  XkbLayout(xkb_context* context, xkb_keymap* keymap, xkb_state* state)
      : context_(context), keymap_(keymap), state_(state) {}

  xkb_context* context_;
  xkb_keymap* keymap_;
  xkb_state* state_;
};

}  // namespace switch_launcher::embedder
