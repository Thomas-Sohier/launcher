#include "keyboard.h"

#include <xkbcommon/xkbcommon-keysyms.h>
#include <xkbcommon/xkbcommon.h>

namespace switch_launcher::embedder {
namespace {

struct KeyMapping {
  uint64_t physical_key = 0;
  uint64_t logical_key = 0;
};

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
constexpr uint32_t kCapsLock = 58;
constexpr uint32_t kNumLock = 69;
constexpr uint32_t kKpAsterisk = 55;
constexpr uint32_t kKp7 = 71;
constexpr uint32_t kKp8 = 72;
constexpr uint32_t kKp9 = 73;
constexpr uint32_t kKpMinus = 74;
constexpr uint32_t kKp4 = 75;
constexpr uint32_t kKp5 = 76;
constexpr uint32_t kKp6 = 77;
constexpr uint32_t kKpPlus = 78;
constexpr uint32_t kKp1 = 79;
constexpr uint32_t kKp2 = 80;
constexpr uint32_t kKp3 = 81;
constexpr uint32_t kKp0 = 82;
constexpr uint32_t kKpDot = 83;
constexpr uint32_t kIntlBackslash = 86;
constexpr uint32_t kKpSlash = 98;
constexpr uint32_t kInsert = 110;
constexpr uint32_t kMenu = 127;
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

// By physical position, as on a US layout.
std::optional<KeyMapping> mapEvdevKey(uint32_t evdev_code) noexcept {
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

    case evdev::kCapsLock:
      return KeyMapping{0x00070039ULL, 0x00100000104ULL};
    case evdev::kNumLock:
      return KeyMapping{0x00070053ULL, 0x0010000010aULL};
    case evdev::kInsert:
      return KeyMapping{0x00070049ULL, 0x00100000407ULL};
    case evdev::kMenu:
      return KeyMapping{0x00070065ULL, 0x00100000505ULL};
    case evdev::kIntlBackslash:
      return KeyMapping{0x00070064ULL, static_cast<uint64_t>('<')};
    case evdev::kKpSlash:
      return KeyMapping{0x00070054ULL, 0x0020000022fULL};
    case evdev::kKpAsterisk:
      return KeyMapping{0x00070055ULL, 0x0020000022aULL};
    case evdev::kKpMinus:
      return KeyMapping{0x00070056ULL, 0x0020000022dULL};
    case evdev::kKpPlus:
      return KeyMapping{0x00070057ULL, 0x0020000022bULL};
    case evdev::kKp1:
      return KeyMapping{0x00070059ULL, 0x00200000231ULL};
    case evdev::kKp2:
      return KeyMapping{0x0007005aULL, 0x00200000232ULL};
    case evdev::kKp3:
      return KeyMapping{0x0007005bULL, 0x00200000233ULL};
    case evdev::kKp4:
      return KeyMapping{0x0007005cULL, 0x00200000234ULL};
    case evdev::kKp5:
      return KeyMapping{0x0007005dULL, 0x00200000235ULL};
    case evdev::kKp6:
      return KeyMapping{0x0007005eULL, 0x00200000236ULL};
    case evdev::kKp7:
      return KeyMapping{0x0007005fULL, 0x00200000237ULL};
    case evdev::kKp8:
      return KeyMapping{0x00070060ULL, 0x00200000238ULL};
    case evdev::kKp9:
      return KeyMapping{0x00070061ULL, 0x00200000239ULL};
    case evdev::kKp0:
      return KeyMapping{0x00070062ULL, 0x00200000230ULL};
    case evdev::kKpDot:
      return KeyMapping{0x00070063ULL, 0x0020000022eULL};

    default:
      return std::nullopt;
  }
}

// The plane of the keys Flutter has no name for.
constexpr uint64_t kGtkPlane = 0x01500000000ULL;

// Keys named by what the layout puts there, wherever it is.
std::optional<uint64_t> namedKey(uint32_t keysym) noexcept {
  if (keysym >= XKB_KEY_F1 && keysym <= XKB_KEY_F12) {
    return 0x00100000801ULL + (keysym - XKB_KEY_F1);
  }
  if (keysym >= XKB_KEY_KP_0 && keysym <= XKB_KEY_KP_9) {
    return 0x00200000230ULL + (keysym - XKB_KEY_KP_0);
  }
  switch (keysym) {
    case XKB_KEY_BackSpace:
      return 0x00100000008ULL;
    case XKB_KEY_Tab:
    case XKB_KEY_ISO_Left_Tab:
      return 0x00100000009ULL;
    case XKB_KEY_Return:
      return 0x0010000000dULL;
    case XKB_KEY_KP_Enter:
      return 0x0020000020dULL;
    case XKB_KEY_Escape:
      return 0x0010000001bULL;
    case XKB_KEY_Delete:
    case XKB_KEY_KP_Delete:
      return 0x0010000007fULL;
    case XKB_KEY_Down:
    case XKB_KEY_KP_Down:
      return 0x00100000301ULL;
    case XKB_KEY_Left:
    case XKB_KEY_KP_Left:
      return 0x00100000302ULL;
    case XKB_KEY_Right:
    case XKB_KEY_KP_Right:
      return 0x00100000303ULL;
    case XKB_KEY_Up:
    case XKB_KEY_KP_Up:
      return 0x00100000304ULL;
    case XKB_KEY_End:
    case XKB_KEY_KP_End:
      return 0x00100000305ULL;
    case XKB_KEY_Home:
    case XKB_KEY_KP_Home:
      return 0x00100000306ULL;
    case XKB_KEY_Next:
    case XKB_KEY_KP_Next:
      return 0x00100000307ULL;
    case XKB_KEY_Prior:
    case XKB_KEY_KP_Prior:
      return 0x00100000308ULL;
    case XKB_KEY_Insert:
    case XKB_KEY_KP_Insert:
      return 0x00100000407ULL;
    case XKB_KEY_Menu:
      return 0x00100000505ULL;
    case XKB_KEY_Caps_Lock:
      return 0x00100000104ULL;
    case XKB_KEY_Num_Lock:
      return 0x0010000010aULL;
    case XKB_KEY_ISO_Level3_Shift:
      return 0x00100000103ULL;  // altGraph
    case XKB_KEY_Control_L:
      return 0x00200000100ULL;
    case XKB_KEY_Control_R:
      return 0x00200000101ULL;
    case XKB_KEY_Shift_L:
      return 0x00200000102ULL;
    case XKB_KEY_Shift_R:
      return 0x00200000103ULL;
    case XKB_KEY_Alt_L:
      return 0x00200000104ULL;
    case XKB_KEY_Alt_R:
      return 0x00200000105ULL;
    case XKB_KEY_Super_L:
    case XKB_KEY_Meta_L:
      return 0x00200000106ULL;
    case XKB_KEY_Super_R:
    case XKB_KEY_Meta_R:
      return 0x00200000107ULL;
    default:
      return std::nullopt;
  }
}

// The character of a keysym, 0 if it types none.
uint32_t printable(uint32_t keysym) noexcept {
  const uint32_t c = xkb_keysym_to_utf32(keysym);
  return c < 0x20 || (c >= 0x7f && c < 0xa0) ? 0 : c;
}

uint64_t logicalKey(uint32_t evdev,
                    uint32_t keysym,
                    const std::optional<KeyMapping>& position) noexcept {
  if (const auto named = namedKey(keysym)) {
    return *named;
  }
  if (const uint32_t c = printable(xkb_keysym_to_lower(keysym))) {
    // A non-Latin layout keeps the US shortcuts of the position.
    if (c > 0xff && position && position->logical_key < 0x80) {
      return position->logical_key;
    }
    return c;
  }
  if (position) {
    return position->logical_key;
  }
  return kGtkPlane | (keysym != 0 ? keysym : evdev);
}

std::string utf8(uint32_t c) {
  std::string out;
  if (c == 0) {
    return out;
  }
  if (c < 0x80) {
    out += static_cast<char>(c);
  } else if (c < 0x800) {
    out += static_cast<char>(0xc0 | (c >> 6));
    out += static_cast<char>(0x80 | (c & 0x3f));
  } else if (c < 0x10000) {
    out += static_cast<char>(0xe0 | (c >> 12));
    out += static_cast<char>(0x80 | ((c >> 6) & 0x3f));
    out += static_cast<char>(0x80 | (c & 0x3f));
  } else {
    out += static_cast<char>(0xf0 | (c >> 18));
    out += static_cast<char>(0x80 | ((c >> 12) & 0x3f));
    out += static_cast<char>(0x80 | ((c >> 6) & 0x3f));
    out += static_cast<char>(0x80 | (c & 0x3f));
  }
  return out;
}

// X keycodes are evdev codes shifted by 8.
constexpr uint32_t kXkbOffset = 8;

}  // namespace

std::string keyMessageJson(const KeyEvent& event) {
  const char* type = event.phase == KeyPhase::kUp ? "keyup" : "keydown";
  return std::string(R"({"type":")") + type +
         R"(","keymap":"linux","toolkit":"gtk","keyCode":)" +
         std::to_string(event.keysym) +
         R"(,"scanCode":)" + std::to_string(event.scan_code) +
         R"(,"modifiers":)" + std::to_string(event.modifiers) +
         R"(,"unicodeScalarValues":)" + std::to_string(event.codepoint) + "}";
}

std::optional<AppLifecycle> lifecycleChange(std::optional<AppLifecycle> told,
                                            bool focused) noexcept {
  const AppLifecycle now =
      focused ? AppLifecycle::kResumed : AppLifecycle::kInactive;
  if (told == now || (!told && !focused)) {
    return std::nullopt;
  }
  return now;
}

uint32_t gdkModifiers(uint32_t x_state) noexcept {
  // Shift, Lock, Control, Mod1 and Mod2 share their bits; Mod4 is Meta.
  constexpr uint32_t kShared = 0x1f;
  constexpr uint32_t kMod4 = 1u << 6;
  constexpr uint32_t kGdkMeta = 1u << 26;
  return (x_state & kShared) | ((x_state & kMod4) != 0 ? kGdkMeta : 0);
}

std::optional<ViewId> Keyboard::focusedView() const noexcept {
  return focused_ ? std::optional(focused_->view) : std::nullopt;
}

KeyEvent Keyboard::event(KeyPhase phase,
                         uint32_t evdev,
                         const HeldKey& key,
                         uint32_t modifiers) {
  const uint32_t codepoint = printable(key.keysym);
  return KeyEvent{
      .phase = phase,
      .physical_key = key.physical_key,
      .logical_key = key.logical_key,
      .character = phase == KeyPhase::kUp ? std::string() : utf8(codepoint),
      .keysym = key.keysym,
      .scan_code = evdev + kXkbOffset,
      .codepoint = codepoint,
      .modifiers = modifiers,
  };
}

Keyboard::Output Keyboard::handle(const KeyboardInput& input, uint64_t now_ns) {
  return std::visit([this, now_ns](const auto& i) { return on(i, now_ns); },
                    input);
}

Keyboard::Output Keyboard::releaseAll() {
  Output out;
  if (!focused_) {
    return out;
  }
  for (const auto& [evdev, key] : focused_->held) {
    KeyEvent up = event(KeyPhase::kUp, evdev, key, 0);
    up.synthesized = true;
    out.events.push_back(std::move(up));
  }
  focused_.reset();
  return out;
}

Keyboard::Output Keyboard::on(const KeyboardFocus& focus, uint64_t) {
  if (focus.view == focusedView()) {
    return {};
  }
  Output out = releaseAll();
  if (focus.view) {
    focused_ = Focused{.view = *focus.view};
  }
  return out;
}

Keyboard::Output Keyboard::on(const KeyboardViewGone& gone, uint64_t) {
  return focusedView() == gone.view ? releaseAll() : Output{};
}

Keyboard::Output Keyboard::on(const PressedKey& press, uint64_t now_ns) {
  Output out;
  if (!focused_) {
    return out;
  }
  focused_->modifiers = press.modifiers;
  // A press of a held key is the server's own repetition.
  if (const auto held = focused_->held.find(press.evdev);
      held != focused_->held.end()) {
    out.events.push_back(event(KeyPhase::kRepeat, press.evdev, held->second,
                               press.modifiers));
    return out;
  }
  const auto position = mapEvdevKey(press.evdev);
  const HeldKey key{
      .physical_key = position ? position->physical_key
                               : kGtkPlane | (press.evdev + kXkbOffset),
      .logical_key = logicalKey(press.evdev, press.keysym, position),
      .keysym = press.keysym,
  };
  focused_->held.emplace(press.evdev, key);
  out.events.push_back(
      event(KeyPhase::kDown, press.evdev, key, press.modifiers));
  // A key that does not repeat (a modifier) leaves the repetition running.
  if (press.repeat) {
    focused_->repeating =
        Repeating{.evdev = press.evdev,
                  .due_ns = now_ns + press.repeat->delay_ns,
                  .interval_ns = press.repeat->interval_ns};
    out.wake_at_ns = focused_->repeating->due_ns;
  }
  return out;
}

Keyboard::Output Keyboard::on(const ReleasedKey& release, uint64_t) {
  Output out;
  if (!focused_) {
    return out;
  }
  focused_->modifiers = release.modifiers;
  const auto held = focused_->held.find(release.evdev);
  // Pressed before we had the keyboard: Flutter never saw it go down.
  if (held == focused_->held.end()) {
    return out;
  }
  out.events.push_back(event(KeyPhase::kUp, release.evdev, held->second,
                             release.modifiers));
  focused_->held.erase(held);
  if (focused_->repeating && focused_->repeating->evdev == release.evdev) {
    focused_->repeating.reset();
  }
  return out;
}

Keyboard::Output Keyboard::tick(uint64_t now_ns) {
  Output out;
  if (!focused_ || !focused_->repeating ||
      now_ns < focused_->repeating->due_ns) {
    return out;
  }
  Repeating& repeating = *focused_->repeating;
  out.events.push_back(event(KeyPhase::kRepeat, repeating.evdev,
                             focused_->held.at(repeating.evdev),
                             focused_->modifiers));
  // From now, not from the due time: a late wake-up does not burst.
  repeating.due_ns = now_ns + repeating.interval_ns;
  out.wake_at_ns = repeating.due_ns;
  return out;
}

std::unique_ptr<XkbLayout> XkbLayout::fromString(std::string_view keymap) {
  xkb_context* context = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
  if (context == nullptr) {
    return nullptr;
  }
  xkb_keymap* map = xkb_keymap_new_from_buffer(
      context, keymap.data(), keymap.size(), XKB_KEYMAP_FORMAT_TEXT_V1,
      XKB_KEYMAP_COMPILE_NO_FLAGS);
  xkb_state* state = map != nullptr ? xkb_state_new(map) : nullptr;
  if (state == nullptr) {
    xkb_keymap_unref(map);
    xkb_context_unref(context);
    return nullptr;
  }
  return std::unique_ptr<XkbLayout>(new XkbLayout(context, map, state));
}

XkbLayout::~XkbLayout() {
  xkb_state_unref(state_);
  xkb_keymap_unref(keymap_);
  xkb_context_unref(context_);
}

void XkbLayout::updateModifiers(uint32_t depressed,
                                uint32_t latched,
                                uint32_t locked,
                                uint32_t group) {
  xkb_state_update_mask(state_, depressed, latched, locked, 0, 0, group);
}

uint32_t XkbLayout::keysym(uint32_t evdev) const {
  return xkb_state_key_get_one_sym(state_, evdev + kXkbOffset);
}

bool XkbLayout::repeats(uint32_t evdev) const {
  return xkb_keymap_key_repeats(keymap_, evdev + kXkbOffset) != 0;
}

uint32_t XkbLayout::modifiers() const {
  uint32_t x_state = 0;
  // In the order of the core X modifier bits.
  const char* const names[] = {XKB_MOD_NAME_SHIFT, XKB_MOD_NAME_CAPS,
                               XKB_MOD_NAME_CTRL,  XKB_MOD_NAME_ALT,
                               XKB_MOD_NAME_NUM,   "Mod3",
                               XKB_MOD_NAME_LOGO};
  uint32_t bit = 1;
  for (const char* name : names) {
    if (xkb_state_mod_name_is_active(state_, name, XKB_STATE_MODS_EFFECTIVE) >
        0) {
      x_state |= bit;
    }
    bit <<= 1;
  }
  return gdkModifiers(x_state);
}

}  // namespace switch_launcher::embedder
