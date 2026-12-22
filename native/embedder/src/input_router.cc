#include "input_router.h"

#include <algorithm>

namespace switch_launcher::embedder {
namespace {

// Linux evdev keycodes (from <linux/input-event-codes.h>), written as plain
// constants so input_router.cc stays portable and self-contained.
namespace evdev {
constexpr uint32_t kEsc = 1;
constexpr uint32_t k1 = 2;
constexpr uint32_t k2 = 3;
constexpr uint32_t k3 = 4;
constexpr uint32_t k4 = 5;
constexpr uint32_t k5 = 6;
constexpr uint32_t k6 = 7;
constexpr uint32_t k7 = 8;
constexpr uint32_t k8 = 9;
constexpr uint32_t k9 = 10;
constexpr uint32_t k0 = 11;
constexpr uint32_t kMinus = 12;
constexpr uint32_t kEqual = 13;
constexpr uint32_t kBackspace = 14;
constexpr uint32_t kTab = 15;
constexpr uint32_t kQ = 16;
constexpr uint32_t kW = 17;
constexpr uint32_t kE = 18;
constexpr uint32_t kR = 19;
constexpr uint32_t kT = 20;
constexpr uint32_t kY = 21;
constexpr uint32_t kU = 22;
constexpr uint32_t kI = 23;
constexpr uint32_t kO = 24;
constexpr uint32_t kP = 25;
constexpr uint32_t kLeftBrace = 26;
constexpr uint32_t kRightBrace = 27;
constexpr uint32_t kEnter = 28;
constexpr uint32_t kLeftCtrl = 29;
constexpr uint32_t kA = 30;
constexpr uint32_t kS = 31;
constexpr uint32_t kD = 32;
constexpr uint32_t kF = 33;
constexpr uint32_t kG = 34;
constexpr uint32_t kH = 35;
constexpr uint32_t kJ = 36;
constexpr uint32_t kK = 37;
constexpr uint32_t kL = 38;
constexpr uint32_t kSemicolon = 39;
constexpr uint32_t kApostrophe = 40;
constexpr uint32_t kGrave = 41;
constexpr uint32_t kLeftShift = 42;
constexpr uint32_t kBackslash = 43;
constexpr uint32_t kZ = 44;
constexpr uint32_t kX = 45;
constexpr uint32_t kC = 46;
constexpr uint32_t kV = 47;
constexpr uint32_t kB = 48;
constexpr uint32_t kN = 49;
constexpr uint32_t kM = 50;
constexpr uint32_t kComma = 51;
constexpr uint32_t kDot = 52;
constexpr uint32_t kSlash = 53;
constexpr uint32_t kRightShift = 54;
constexpr uint32_t kLeftAlt = 56;
constexpr uint32_t kSpace = 57;
constexpr uint32_t kF1 = 59;
constexpr uint32_t kF2 = 60;
constexpr uint32_t kF3 = 61;
constexpr uint32_t kF4 = 62;
constexpr uint32_t kF5 = 63;
constexpr uint32_t kF6 = 64;
constexpr uint32_t kF7 = 65;
constexpr uint32_t kF8 = 66;
constexpr uint32_t kF9 = 67;
constexpr uint32_t kF10 = 68;
constexpr uint32_t kF11 = 87;
constexpr uint32_t kF12 = 88;
constexpr uint32_t kKpEnter = 96;
constexpr uint32_t kRightCtrl = 97;
constexpr uint32_t kRightAlt = 100;
constexpr uint32_t kHome = 102;
constexpr uint32_t kUp = 103;
constexpr uint32_t kPageUp = 104;
constexpr uint32_t kLeft = 105;
constexpr uint32_t kRight = 106;
constexpr uint32_t kEnd = 107;
constexpr uint32_t kDown = 108;
constexpr uint32_t kPageDown = 109;
constexpr uint32_t kDelete = 111;
constexpr uint32_t kLeftMeta = 125;
constexpr uint32_t kRightMeta = 126;
}  // namespace evdev

// Flutter PhysicalKeyboardKey USB HID usage IDs (page 0x07).
constexpr uint64_t kHidKeyboardBase = 0x00070000ULL;

constexpr KeyMapping letterKey(char lower) noexcept {
  // USB HID keyA..keyZ are contiguous: 0x04..0x1D.
  const uint64_t physical =
      kHidKeyboardBase | static_cast<uint64_t>(0x04 + (lower - 'a'));
  const uint64_t logical = static_cast<uint64_t>(lower);
  return KeyMapping{physical, logical};
}

constexpr KeyMapping digitKey(char digit) noexcept {
  // USB HID digit1..digit9 are 0x1E..0x26, digit0 is 0x27.
  const uint64_t usage =
      digit == '0' ? 0x27ULL : static_cast<uint64_t>(0x1E + (digit - '1'));
  return KeyMapping{kHidKeyboardBase | usage, static_cast<uint64_t>(digit)};
}

}  // namespace

std::vector<NormalizedPointerEvent> InputRouter::touchDown(
    ViewId view_id,
    int32_t touch_id,
    double x,
    double y,
    int64_t timestamp_us) {
  std::vector<NormalizedPointerEvent> events;
  if (auto it = active_touches_.find(touch_id); it != active_touches_.end()) {
    // Close the stale sequence cleanly before starting a new one.
    events.push_back(NormalizedPointerEvent{
        .view_id = it->second.view_id,
        .device_id = it->second.device_id,
        .phase = PointerPhase::kCancel,
        .kind = PointerDeviceKind::kTouch,
        .x = it->second.x,
        .y = it->second.y,
        .timestamp_us = timestamp_us,
        .buttons = 0,
    });
    events.push_back(NormalizedPointerEvent{
        .view_id = it->second.view_id,
        .device_id = it->second.device_id,
        .phase = PointerPhase::kRemove,
        .kind = PointerDeviceKind::kTouch,
        .x = it->second.x,
        .y = it->second.y,
        .timestamp_us = timestamp_us,
        .buttons = 0,
    });
    active_touches_.erase(it);
  }

  const int32_t device_id = touchDeviceId(touch_id);
  active_touches_.emplace(touch_id, TouchState{
                                        .view_id = view_id,
                                        .device_id = device_id,
                                        .x = x,
                                        .y = y,
                                    });

  events.push_back(NormalizedPointerEvent{
      .view_id = view_id,
      .device_id = device_id,
      .phase = PointerPhase::kAdd,
      .kind = PointerDeviceKind::kTouch,
      .x = x,
      .y = y,
      .timestamp_us = timestamp_us,
      .buttons = 0,
  });
  events.push_back(NormalizedPointerEvent{
      .view_id = view_id,
      .device_id = device_id,
      .phase = PointerPhase::kDown,
      .kind = PointerDeviceKind::kTouch,
      .x = x,
      .y = y,
      .timestamp_us = timestamp_us,
      .buttons = kPointerButtonPrimary,
  });
  return events;
}

std::vector<NormalizedPointerEvent> InputRouter::touchMove(
    int32_t touch_id,
    double x,
    double y,
    int64_t timestamp_us) {
  auto it = active_touches_.find(touch_id);
  if (it == active_touches_.end()) {
    return {};
  }
  it->second.x = x;
  it->second.y = y;
  return {NormalizedPointerEvent{
      .view_id = it->second.view_id,
      .device_id = it->second.device_id,
      .phase = PointerPhase::kMove,
      .kind = PointerDeviceKind::kTouch,
      .x = x,
      .y = y,
      .timestamp_us = timestamp_us,
      .buttons = kPointerButtonPrimary,
  }};
}

std::vector<NormalizedPointerEvent> InputRouter::touchUp(int32_t touch_id,
                                                         int64_t timestamp_us) {
  auto it = active_touches_.find(touch_id);
  if (it == active_touches_.end()) {
    return {};
  }
  const TouchState state = it->second;
  active_touches_.erase(it);
  return {
      NormalizedPointerEvent{
          .view_id = state.view_id,
          .device_id = state.device_id,
          .phase = PointerPhase::kUp,
          .kind = PointerDeviceKind::kTouch,
          .x = state.x,
          .y = state.y,
          .timestamp_us = timestamp_us,
          .buttons = 0,
      },
      NormalizedPointerEvent{
          .view_id = state.view_id,
          .device_id = state.device_id,
          .phase = PointerPhase::kRemove,
          .kind = PointerDeviceKind::kTouch,
          .x = state.x,
          .y = state.y,
          .timestamp_us = timestamp_us,
          .buttons = 0,
      },
  };
}

std::vector<NormalizedPointerEvent> InputRouter::touchUp(int32_t touch_id,
                                                         double x,
                                                         double y,
                                                         int64_t timestamp_us) {
  auto it = active_touches_.find(touch_id);
  if (it == active_touches_.end()) {
    return {};
  }
  it->second.x = x;
  it->second.y = y;
  return touchUp(touch_id, timestamp_us);
}

std::vector<NormalizedPointerEvent> InputRouter::touchCancel(
    int32_t touch_id,
    int64_t timestamp_us) {
  auto it = active_touches_.find(touch_id);
  if (it == active_touches_.end()) {
    return {};
  }
  const TouchState state = it->second;
  active_touches_.erase(it);
  return {
      NormalizedPointerEvent{
          .view_id = state.view_id,
          .device_id = state.device_id,
          .phase = PointerPhase::kCancel,
          .kind = PointerDeviceKind::kTouch,
          .x = state.x,
          .y = state.y,
          .timestamp_us = timestamp_us,
          .buttons = 0,
      },
      NormalizedPointerEvent{
          .view_id = state.view_id,
          .device_id = state.device_id,
          .phase = PointerPhase::kRemove,
          .kind = PointerDeviceKind::kTouch,
          .x = state.x,
          .y = state.y,
          .timestamp_us = timestamp_us,
          .buttons = 0,
      },
  };
}

std::vector<NormalizedPointerEvent> InputRouter::touchCancelAll(
    int64_t timestamp_us) {
  std::vector<int32_t> ids;
  ids.reserve(active_touches_.size());
  for (const auto& [id, _] : active_touches_) {
    ids.push_back(id);
  }
  std::sort(ids.begin(), ids.end());

  std::vector<NormalizedPointerEvent> events;
  events.reserve(ids.size() * 2);
  for (int32_t id : ids) {
    auto batch = touchCancel(id, timestamp_us);
    events.insert(events.end(), batch.begin(), batch.end());
  }
  return events;
}

void InputRouter::ensureMouseAdded(ViewId view_id,
                                   double x,
                                   double y,
                                   int64_t timestamp_us,
                                   std::vector<NormalizedPointerEvent>& out) {
  if (mouse_.added) {
    return;
  }
  mouse_.added = true;
  mouse_.view_id = view_id;
  mouse_.x = x;
  mouse_.y = y;
  out.push_back(NormalizedPointerEvent{
      .view_id = view_id,
      .device_id = kMouseDeviceId,
      .phase = PointerPhase::kAdd,
      .kind = PointerDeviceKind::kMouse,
      .x = x,
      .y = y,
      .timestamp_us = timestamp_us,
      .buttons = 0,
  });
}

std::vector<NormalizedPointerEvent> InputRouter::pointerEnter(
    ViewId view_id,
    double x,
    double y,
    int64_t timestamp_us) {
  std::vector<NormalizedPointerEvent> events;
  if (mouse_.added && mouse_.view_id != view_id && mouse_.buttons == 0) {
    events.push_back(NormalizedPointerEvent{
        .view_id = mouse_.view_id,
        .device_id = kMouseDeviceId,
        .phase = PointerPhase::kRemove,
        .kind = PointerDeviceKind::kMouse,
        .x = mouse_.x,
        .y = mouse_.y,
        .timestamp_us = timestamp_us,
        .buttons = 0,
    });
    mouse_.added = false;
  }

  ensureMouseAdded(view_id, x, y, timestamp_us, events);
  mouse_.x = x;
  mouse_.y = y;
  if (mouse_.buttons == 0) {
    mouse_.view_id = view_id;
  }
  events.push_back(NormalizedPointerEvent{
      .view_id = mouse_.view_id,
      .device_id = kMouseDeviceId,
      .phase = mouse_.buttons == 0 ? PointerPhase::kHover : PointerPhase::kMove,
      .kind = PointerDeviceKind::kMouse,
      .x = x,
      .y = y,
      .timestamp_us = timestamp_us,
      .buttons = mouse_.buttons,
  });
  return events;
}

std::vector<NormalizedPointerEvent> InputRouter::pointerLeave(
    int64_t timestamp_us) {
  if (!mouse_.added) {
    return {};
  }
  std::vector<NormalizedPointerEvent> events;
  if (mouse_.buttons != 0) {
    events.push_back(NormalizedPointerEvent{
        .view_id = mouse_.view_id,
        .device_id = kMouseDeviceId,
        .phase = PointerPhase::kCancel,
        .kind = PointerDeviceKind::kMouse,
        .x = mouse_.x,
        .y = mouse_.y,
        .timestamp_us = timestamp_us,
        .buttons = 0,
    });
  }
  events.push_back(NormalizedPointerEvent{
      .view_id = mouse_.view_id,
      .device_id = kMouseDeviceId,
      .phase = PointerPhase::kRemove,
      .kind = PointerDeviceKind::kMouse,
      .x = mouse_.x,
      .y = mouse_.y,
      .timestamp_us = timestamp_us,
      .buttons = 0,
  });
  mouse_.added = false;
  mouse_.buttons = 0;
  return events;
}

std::vector<NormalizedPointerEvent> InputRouter::pointerMotion(
    ViewId view_id,
    double x,
    double y,
    int64_t timestamp_us) {
  std::vector<NormalizedPointerEvent> events;
  if (!mouse_.added) {
    ensureMouseAdded(view_id, x, y, timestamp_us, events);
  } else if (mouse_.buttons == 0 && mouse_.view_id != view_id) {
    events.push_back(NormalizedPointerEvent{
        .view_id = mouse_.view_id,
        .device_id = kMouseDeviceId,
        .phase = PointerPhase::kRemove,
        .kind = PointerDeviceKind::kMouse,
        .x = mouse_.x,
        .y = mouse_.y,
        .timestamp_us = timestamp_us,
        .buttons = 0,
    });
    mouse_.added = false;
    ensureMouseAdded(view_id, x, y, timestamp_us, events);
  }

  mouse_.x = x;
  mouse_.y = y;
  events.push_back(NormalizedPointerEvent{
      .view_id = mouse_.view_id,
      .device_id = kMouseDeviceId,
      .phase = mouse_.buttons == 0 ? PointerPhase::kHover : PointerPhase::kMove,
      .kind = PointerDeviceKind::kMouse,
      .x = x,
      .y = y,
      .timestamp_us = timestamp_us,
      .buttons = mouse_.buttons,
  });
  return events;
}

std::vector<NormalizedPointerEvent> InputRouter::pointerButton(
    ViewId view_id,
    int64_t button_mask,
    bool pressed,
    double x,
    double y,
    int64_t timestamp_us) {
  std::vector<NormalizedPointerEvent> events;
  if (!mouse_.added) {
    ensureMouseAdded(view_id, x, y, timestamp_us, events);
  } else if (mouse_.buttons == 0 && mouse_.view_id != view_id) {
    events.push_back(NormalizedPointerEvent{
        .view_id = mouse_.view_id,
        .device_id = kMouseDeviceId,
        .phase = PointerPhase::kRemove,
        .kind = PointerDeviceKind::kMouse,
        .x = mouse_.x,
        .y = mouse_.y,
        .timestamp_us = timestamp_us,
        .buttons = 0,
    });
    mouse_.added = false;
    ensureMouseAdded(view_id, x, y, timestamp_us, events);
  }

  mouse_.x = x;
  mouse_.y = y;
  const int64_t prev_buttons = mouse_.buttons;
  if (pressed) {
    mouse_.buttons |= button_mask;
    if (prev_buttons == mouse_.buttons) {
      return events;
    }
    events.push_back(NormalizedPointerEvent{
        .view_id = mouse_.view_id,
        .device_id = kMouseDeviceId,
        .phase = prev_buttons == 0 ? PointerPhase::kDown : PointerPhase::kMove,
        .kind = PointerDeviceKind::kMouse,
        .x = x,
        .y = y,
        .timestamp_us = timestamp_us,
        .buttons = mouse_.buttons,
    });
    return events;
  }

  mouse_.buttons &= ~button_mask;
  if (prev_buttons == mouse_.buttons) {
    return events;
  }
  events.push_back(NormalizedPointerEvent{
      .view_id = mouse_.view_id,
      .device_id = kMouseDeviceId,
      .phase = mouse_.buttons == 0 ? PointerPhase::kUp : PointerPhase::kMove,
      .kind = PointerDeviceKind::kMouse,
      .x = x,
      .y = y,
      .timestamp_us = timestamp_us,
      .buttons = mouse_.buttons,
  });
  return events;
}

std::optional<KeyMapping> InputRouter::mapEvdevKey(
    uint32_t evdev_code) noexcept {
  switch (evdev_code) {
    // Navigation & control keys (Flutter LogicalKeyboardKey values).
    case evdev::kEnter:
      return KeyMapping{0x00070028ULL, 0x0010000000dULL};
    case evdev::kEsc:
      return KeyMapping{0x00070029ULL, 0x0010000001bULL};
    case evdev::kBackspace:
      return KeyMapping{0x0007002aULL, 0x00100000008ULL};
    case evdev::kTab:
      return KeyMapping{0x0007002bULL, 0x00100000009ULL};
    case evdev::kSpace:
      return KeyMapping{0x0007002cULL, 0x00000000020ULL};
    case evdev::kHome:
      return KeyMapping{0x0007004aULL, 0x00100000306ULL};
    case evdev::kPageUp:
      return KeyMapping{0x0007004bULL, 0x00100000308ULL};
    case evdev::kDelete:
      return KeyMapping{0x0007004cULL, 0x0010000007fULL};
    case evdev::kEnd:
      return KeyMapping{0x0007004dULL, 0x00100000305ULL};
    case evdev::kPageDown:
      return KeyMapping{0x0007004eULL, 0x00100000307ULL};
    case evdev::kRight:
      return KeyMapping{0x0007004fULL, 0x00100000303ULL};
    case evdev::kLeft:
      return KeyMapping{0x00070050ULL, 0x00100000302ULL};
    case evdev::kDown:
      return KeyMapping{0x00070051ULL, 0x00100000301ULL};
    case evdev::kUp:
      return KeyMapping{0x00070052ULL, 0x00100000304ULL};
    case evdev::kKpEnter:
      return KeyMapping{0x00070058ULL, 0x0020000020dULL};

    // Function keys F1..F12.
    case evdev::kF1:
      return KeyMapping{0x0007003aULL, 0x00100000801ULL};
    case evdev::kF2:
      return KeyMapping{0x0007003bULL, 0x00100000802ULL};
    case evdev::kF3:
      return KeyMapping{0x0007003cULL, 0x00100000803ULL};
    case evdev::kF4:
      return KeyMapping{0x0007003dULL, 0x00100000804ULL};
    case evdev::kF5:
      return KeyMapping{0x0007003eULL, 0x00100000805ULL};
    case evdev::kF6:
      return KeyMapping{0x0007003fULL, 0x00100000806ULL};
    case evdev::kF7:
      return KeyMapping{0x00070040ULL, 0x00100000807ULL};
    case evdev::kF8:
      return KeyMapping{0x00070041ULL, 0x00100000808ULL};
    case evdev::kF9:
      return KeyMapping{0x00070042ULL, 0x00100000809ULL};
    case evdev::kF10:
      return KeyMapping{0x00070043ULL, 0x0010000080aULL};
    case evdev::kF11:
      return KeyMapping{0x00070044ULL, 0x0010000080bULL};
    case evdev::kF12:
      return KeyMapping{0x00070045ULL, 0x0010000080cULL};

    // Modifiers.
    case evdev::kLeftCtrl:
      return KeyMapping{0x000700e0ULL, 0x00200000100ULL};
    case evdev::kRightCtrl:
      return KeyMapping{0x000700e4ULL, 0x00200000101ULL};
    case evdev::kLeftShift:
      return KeyMapping{0x000700e1ULL, 0x00200000102ULL};
    case evdev::kRightShift:
      return KeyMapping{0x000700e5ULL, 0x00200000103ULL};
    case evdev::kLeftAlt:
      return KeyMapping{0x000700e2ULL, 0x00200000104ULL};
    case evdev::kRightAlt:
      return KeyMapping{0x000700e6ULL, 0x00200000105ULL};
    case evdev::kLeftMeta:
      return KeyMapping{0x000700e3ULL, 0x00200000106ULL};
    case evdev::kRightMeta:
      return KeyMapping{0x000700e7ULL, 0x00200000107ULL};

    // Digits.
    case evdev::k1:
      return digitKey('1');
    case evdev::k2:
      return digitKey('2');
    case evdev::k3:
      return digitKey('3');
    case evdev::k4:
      return digitKey('4');
    case evdev::k5:
      return digitKey('5');
    case evdev::k6:
      return digitKey('6');
    case evdev::k7:
      return digitKey('7');
    case evdev::k8:
      return digitKey('8');
    case evdev::k9:
      return digitKey('9');
    case evdev::k0:
      return digitKey('0');

    // Letters.
    case evdev::kA:
      return letterKey('a');
    case evdev::kB:
      return letterKey('b');
    case evdev::kC:
      return letterKey('c');
    case evdev::kD:
      return letterKey('d');
    case evdev::kE:
      return letterKey('e');
    case evdev::kF:
      return letterKey('f');
    case evdev::kG:
      return letterKey('g');
    case evdev::kH:
      return letterKey('h');
    case evdev::kI:
      return letterKey('i');
    case evdev::kJ:
      return letterKey('j');
    case evdev::kK:
      return letterKey('k');
    case evdev::kL:
      return letterKey('l');
    case evdev::kM:
      return letterKey('m');
    case evdev::kN:
      return letterKey('n');
    case evdev::kO:
      return letterKey('o');
    case evdev::kP:
      return letterKey('p');
    case evdev::kQ:
      return letterKey('q');
    case evdev::kR:
      return letterKey('r');
    case evdev::kS:
      return letterKey('s');
    case evdev::kT:
      return letterKey('t');
    case evdev::kU:
      return letterKey('u');
    case evdev::kV:
      return letterKey('v');
    case evdev::kW:
      return letterKey('w');
    case evdev::kX:
      return letterKey('x');
    case evdev::kY:
      return letterKey('y');
    case evdev::kZ:
      return letterKey('z');

    // Punctuation.
    case evdev::kMinus:
      return KeyMapping{0x0007002dULL, static_cast<uint64_t>('-')};
    case evdev::kEqual:
      return KeyMapping{0x0007002eULL, static_cast<uint64_t>('=')};
    case evdev::kLeftBrace:
      return KeyMapping{0x0007002fULL, static_cast<uint64_t>('[')};
    case evdev::kRightBrace:
      return KeyMapping{0x00070030ULL, static_cast<uint64_t>(']')};
    case evdev::kBackslash:
      return KeyMapping{0x00070031ULL, static_cast<uint64_t>('\\')};
    case evdev::kSemicolon:
      return KeyMapping{0x00070033ULL, static_cast<uint64_t>(';')};
    case evdev::kApostrophe:
      return KeyMapping{0x00070034ULL, static_cast<uint64_t>('\'')};
    case evdev::kGrave:
      return KeyMapping{0x00070035ULL, static_cast<uint64_t>('`')};
    case evdev::kComma:
      return KeyMapping{0x00070036ULL, static_cast<uint64_t>(',')};
    case evdev::kDot:
      return KeyMapping{0x00070037ULL, static_cast<uint64_t>('.')};
    case evdev::kSlash:
      return KeyMapping{0x00070038ULL, static_cast<uint64_t>('/')};

    default:
      return std::nullopt;
  }
}

std::string InputRouter::defaultCharacterForEvdev(uint32_t evdev_code,
                                                  bool shift) {
  auto mapping = mapEvdevKey(evdev_code);
  if (!mapping.has_value()) {
    return {};
  }
  const uint64_t logical = mapping->logical_key;
  if (logical < 0x20 || logical > 0x7E) {
    return {};
  }
  char c = static_cast<char>(logical);
  if (shift) {
    if (c >= 'a' && c <= 'z') {
      c = static_cast<char>(c - 'a' + 'A');
    } else {
      switch (c) {
        case '1':
          c = '!';
          break;
        case '2':
          c = '@';
          break;
        case '3':
          c = '#';
          break;
        case '4':
          c = '$';
          break;
        case '5':
          c = '%';
          break;
        case '6':
          c = '^';
          break;
        case '7':
          c = '&';
          break;
        case '8':
          c = '*';
          break;
        case '9':
          c = '(';
          break;
        case '0':
          c = ')';
          break;
        case '-':
          c = '_';
          break;
        case '=':
          c = '+';
          break;
        case '[':
          c = '{';
          break;
        case ']':
          c = '}';
          break;
        case '\\':
          c = '|';
          break;
        case ';':
          c = ':';
          break;
        case '\'':
          c = '"';
          break;
        case '`':
          c = '~';
          break;
        case ',':
          c = '<';
          break;
        case '.':
          c = '>';
          break;
        case '/':
          c = '?';
          break;
        default:
          break;
      }
    }
  }
  return std::string(1, c);
}

std::optional<NormalizedKeyEvent> InputRouter::translateEvdevKey(
    ViewId view_id,
    uint32_t evdev_code,
    KeyPhase phase,
    int64_t timestamp_us,
    std::optional<std::string> character,
    bool shift) const {
  auto mapping = mapEvdevKey(evdev_code);
  if (!mapping.has_value()) {
    return std::nullopt;
  }

  std::string text;
  if (phase != KeyPhase::kUp) {
    if (character.has_value()) {
      text = std::move(*character);
    } else {
      text = defaultCharacterForEvdev(evdev_code, shift);
    }
  }

  return NormalizedKeyEvent{
      .view_id = view_id,
      .phase = phase,
      .physical_key = mapping->physical_key,
      .logical_key = mapping->logical_key,
      .character = std::move(text),
      .timestamp_us = timestamp_us,
  };
}

}  // namespace switch_launcher::embedder
