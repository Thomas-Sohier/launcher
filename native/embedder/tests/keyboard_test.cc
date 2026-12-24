#include "keyboard.h"

#include <xkbcommon/xkbcommon-keysyms.h>
#include <xkbcommon/xkbcommon.h>

#include <cstdlib>
#include <iostream>
#include <memory>
#include <string>

namespace {

using namespace switch_launcher::embedder;

int g_failures = 0;

void check(bool condition, const char* expr, int line) {
  if (!condition) {
    std::cerr << "FAIL line " << line << ": " << expr << '\n';
    ++g_failures;
  }
}

#define CHECK(expr) check((expr), #expr, __LINE__)

constexpr uint64_t kMs = 1'000'000;
constexpr KeyRepeatRate kRate{.delay_ns = 600 * kMs, .interval_ns = 40 * kMs};

constexpr uint32_t kEvdevQ = 16;
constexpr uint32_t kEvdevLeftShift = 42;
constexpr uint32_t kEvdevDown = 108;

PressedKey down(uint32_t evdev, uint32_t keysym) {
  return {.evdev = evdev, .keysym = keysym, .modifiers = 0, .repeat = kRate};
}

ReleasedKey up(uint32_t evdev) { return {.evdev = evdev, .modifiers = 0}; }

Keyboard focused(ViewId view = kMainViewId) {
  Keyboard keyboard;
  keyboard.handle(KeyboardFocus{.view = view}, 0);
  return keyboard;
}

// The event of a single key pressed on a fresh keyboard.
KeyEvent pressed(uint32_t evdev, uint32_t keysym) {
  Keyboard keyboard = focused();
  const auto out = keyboard.handle(down(evdev, keysym), 0);
  CHECK(out.events.size() == 1);
  return out.events.empty() ? KeyEvent{} : out.events.front();
}

void checkKey(uint32_t evdev,
              uint32_t keysym,
              uint64_t physical,
              uint64_t logical,
              const std::string& character,
              int line) {
  const KeyEvent event = pressed(evdev, keysym);
  check(event.phase == KeyPhase::kDown, "down", line);
  check(event.physical_key == physical, "physical", line);
  check(event.logical_key == logical, "logical", line);
  check(event.character == character, "character", line);
}

#define CHECK_KEY(...) checkKey(__VA_ARGS__, __LINE__)

void testKeyMapping() {
  // Navigation keys used by NavigationInputRegion.
  CHECK_KEY(103, XKB_KEY_Up, 0x00070052, 0x00100000304, "");
  CHECK_KEY(108, XKB_KEY_Down, 0x00070051, 0x00100000301, "");
  CHECK_KEY(105, XKB_KEY_Left, 0x00070050, 0x00100000302, "");
  CHECK_KEY(106, XKB_KEY_Right, 0x0007004f, 0x00100000303, "");
  CHECK_KEY(28, XKB_KEY_Return, 0x00070028, 0x0010000000d, "");
  CHECK_KEY(96, XKB_KEY_KP_Enter, 0x00070058, 0x0020000020d, "");
  CHECK_KEY(1, XKB_KEY_Escape, 0x00070029, 0x0010000001b, "");
  CHECK_KEY(14, XKB_KEY_BackSpace, 0x0007002a, 0x00100000008, "");
  CHECK_KEY(104, XKB_KEY_Prior, 0x0007004b, 0x00100000308, "");
  CHECK_KEY(109, XKB_KEY_Next, 0x0007004e, 0x00100000307, "");
  CHECK_KEY(45, XKB_KEY_x, 0x0007001b, 'x', "x");
  // Shifted: the logical key stays the lower-case one.
  CHECK_KEY(21, XKB_KEY_Y, 0x0007001c, 'y', "Y");
  CHECK_KEY(57, XKB_KEY_space, 0x0007002c, 0x20, " ");
  CHECK_KEY(59, XKB_KEY_F1, 0x0007003a, 0x00100000801, "");
  CHECK_KEY(79, XKB_KEY_KP_1, 0x00070059, 0x00200000231, "1");
  CHECK_KEY(79, XKB_KEY_KP_End, 0x00070059, 0x00100000305, "");
  CHECK_KEY(18, XKB_KEY_EuroSign, 0x00070008, 'e', "\xe2\x82\xac");
  CHECK_KEY(30, XKB_KEY_eacute, 0x00070004, 0xe9, "\xc3\xa9");
  // A non-Latin layout keeps the shortcut of the position.
  CHECK_KEY(45, XKB_KEY_Cyrillic_che, 0x0007001b, 'x', "\xd1\x87");
  // Unknown to us, still a key: it must wake the screen.
  CHECK_KEY(200, 0x1008ff13 /* XF86AudioRaiseVolume */, 0x015000000d0,
            0x0151008ff13, "");
  // The logical key follows the layout, wherever it is remapped.
  CHECK_KEY(58, XKB_KEY_Escape, 0x00070039, 0x0010000001b, "");
}

// The physical Q of an AZERTY keyboard types "a", through a real keymap.
void testAzertyKeymap() {
  xkb_context* context = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
  const xkb_rule_names names = {.rules = "evdev",
                                .model = "pc105",
                                .layout = "fr",
                                .variant = nullptr,
                                .options = nullptr};
  xkb_keymap* keymap =
      xkb_keymap_new_from_names(context, &names, XKB_KEYMAP_COMPILE_NO_FLAGS);
  CHECK(keymap != nullptr);
  if (keymap == nullptr) {
    xkb_context_unref(context);
    return;
  }
  char* text = xkb_keymap_get_as_string(keymap, XKB_KEYMAP_FORMAT_TEXT_V1);
  const auto layout = XkbLayout::fromString(text);
  CHECK(layout != nullptr);
  if (layout != nullptr) {
    CHECK(layout->keysym(kEvdevQ) == XKB_KEY_a);
    CHECK_KEY(kEvdevQ, layout->keysym(kEvdevQ), 0x00070014, 'a', "a");
    CHECK(layout->repeats(kEvdevQ));
    CHECK(!layout->repeats(kEvdevLeftShift));
    CHECK(layout->modifiers() == 0);
    const uint32_t shift = 1u << xkb_keymap_mod_get_index(
        keymap, XKB_MOD_NAME_SHIFT);
    layout->updateModifiers(shift, 0, 0, 0);
    CHECK(layout->keysym(kEvdevQ) == XKB_KEY_A);
    CHECK(layout->modifiers() == 1);
  }
  CHECK(XkbLayout::fromString("not a keymap") == nullptr);
  free(text);
  xkb_keymap_unref(keymap);
  xkb_context_unref(context);
}

void testPressAndReleaseArePaired() {
  Keyboard keyboard = focused();
  keyboard.handle(down(kEvdevQ, XKB_KEY_A), 0);
  // Released after Shift: the key is still the one that went down.
  const auto out = keyboard.handle(up(kEvdevQ), 1);
  CHECK(out.events.size() == 1);
  CHECK(out.events[0].phase == KeyPhase::kUp);
  CHECK(out.events[0].logical_key == 'a');
  CHECK(out.events[0].character.empty());
  CHECK(!out.events[0].synthesized);
  CHECK(keyboard.handle(up(kEvdevQ), 2).events.empty());
}

void testRepetitionIsOurs() {
  Keyboard keyboard = focused();
  auto out = keyboard.handle(down(kEvdevDown, XKB_KEY_Down), 1000 * kMs);
  CHECK(out.wake_at_ns == 1600 * kMs);
  CHECK(keyboard.tick(1599 * kMs).events.empty());

  out = keyboard.tick(1600 * kMs);
  CHECK(out.events.size() == 1);
  CHECK(out.events[0].phase == KeyPhase::kRepeat);
  CHECK(out.events[0].logical_key == 0x00100000301);
  CHECK(out.wake_at_ns == 1640 * kMs);

  // A late wake-up repeats once, not once per missed interval.
  out = keyboard.tick(1900 * kMs);
  CHECK(out.events.size() == 1);
  CHECK(out.wake_at_ns == 1940 * kMs);

  // A modifier does not stop it.
  keyboard.handle(PressedKey{.evdev = kEvdevLeftShift,
                             .keysym = XKB_KEY_Shift_L,
                             .modifiers = 0,
                             .repeat = std::nullopt},
                  1910 * kMs);
  out = keyboard.tick(1940 * kMs);
  CHECK(out.events.size() == 1 && out.events[0].logical_key == 0x00100000301);

  keyboard.handle(up(kEvdevDown), 1950 * kMs);
  out = keyboard.tick(2000 * kMs);
  CHECK(out.events.empty());
  CHECK(!out.wake_at_ns);
}

void testTheLastRepeatingKeyRepeats() {
  Keyboard keyboard = focused();
  keyboard.handle(down(kEvdevDown, XKB_KEY_Down), 0);
  keyboard.handle(down(kEvdevQ, XKB_KEY_a), 100 * kMs);
  CHECK(keyboard.tick(600 * kMs).events.empty());
  const auto out = keyboard.tick(700 * kMs);
  CHECK(out.events.size() == 1 && out.events[0].logical_key == 'a');
  // Releasing the other one leaves it running.
  keyboard.handle(up(kEvdevDown), 710 * kMs);
  CHECK(keyboard.tick(740 * kMs).events.size() == 1);
}

void testTheServerCanRepeatItself() {
  Keyboard keyboard = focused();
  const PressedKey press{.evdev = kEvdevDown,
                         .keysym = XKB_KEY_Down,
                         .modifiers = 0,
                         .repeat = std::nullopt};
  CHECK(!keyboard.handle(press, 0).wake_at_ns);
  const auto out = keyboard.handle(press, 600 * kMs);
  CHECK(out.events.size() == 1 && out.events[0].phase == KeyPhase::kRepeat);
}

void testLosingTheFocusReleasesEverything() {
  Keyboard keyboard = focused(kGuideViewId);
  CHECK(keyboard.focusedView() == kGuideViewId);
  keyboard.handle(down(kEvdevDown, XKB_KEY_Down), 0);
  keyboard.handle(down(kEvdevQ, XKB_KEY_a), 0);

  const auto out = keyboard.handle(KeyboardFocus{.view = std::nullopt}, 1);
  CHECK(out.events.size() == 2);
  for (const KeyEvent& event : out.events) {
    CHECK(event.phase == KeyPhase::kUp);
    CHECK(event.synthesized);
  }
  CHECK(!keyboard.focusedView());
  CHECK(keyboard.tick(10'000 * kMs).events.empty());
  // The real release comes later, or keys are pressed elsewhere.
  CHECK(keyboard.handle(up(kEvdevDown), 2).events.empty());
  CHECK(keyboard.handle(down(kEvdevDown, XKB_KEY_Down), 3).events.empty());
}

// The Guide menu closes while a key is held.
void testMovingTheFocusReleasesAndForgets() {
  Keyboard keyboard = focused(kGuideViewId);
  keyboard.handle(down(1, XKB_KEY_Escape), 0);
  const auto out = keyboard.handle(KeyboardFocus{.view = kMainViewId}, 1);
  CHECK(out.events.size() == 1 && out.events[0].phase == KeyPhase::kUp);
  CHECK(keyboard.focusedView() == kMainViewId);
  CHECK(keyboard.handle(up(1), 2).events.empty());
  // The same view again keeps what is held.
  keyboard.handle(down(kEvdevQ, XKB_KEY_a), 3);
  CHECK(keyboard.handle(KeyboardFocus{.view = kMainViewId}, 4).events.empty());
  CHECK(keyboard.handle(up(kEvdevQ), 5).events.size() == 1);
}

void testADestroyedSurfaceReleasesItsKeys() {
  Keyboard keyboard = focused(kGuideViewId);
  keyboard.handle(down(kEvdevQ, XKB_KEY_a), 0);
  CHECK(keyboard.handle(KeyboardViewGone{.view = kMainViewId}, 1)
            .events.empty());
  CHECK(keyboard.handle(KeyboardViewGone{.view = kGuideViewId}, 2)
            .events.size() == 1);
  CHECK(!keyboard.focusedView());
}

void testRawKeyMessage() {
  CHECK(keyMessageJson(pressed(kEvdevQ, XKB_KEY_a)) ==
        R"({"type":"keydown","keymap":"linux","toolkit":"gtk","keyCode":97,)"
        R"("scanCode":24,"modifiers":0,"unicodeScalarValues":97})");
  // Shift, Control and Mod4 of the core X state.
  CHECK(gdkModifiers(1u | 4u | 64u) == (1u | 4u | (1u << 26)));
}

void testLifecycleFollowsTheFocus() {
  // Never focused: the app keeps its default.
  CHECK(!lifecycleChange(std::nullopt, false));
  CHECK(lifecycleChange(std::nullopt, true) == AppLifecycle::kResumed);
  CHECK(!lifecycleChange(AppLifecycle::kResumed, true));
  CHECK(lifecycleChange(AppLifecycle::kResumed, false) ==
        AppLifecycle::kInactive);
  CHECK(!lifecycleChange(AppLifecycle::kInactive, false));
  CHECK(lifecycleChange(AppLifecycle::kInactive, true) ==
        AppLifecycle::kResumed);
}

}  // namespace

int main() {
  testLifecycleFollowsTheFocus();
  testKeyMapping();
  testAzertyKeymap();
  testPressAndReleaseArePaired();
  testRepetitionIsOurs();
  testTheLastRepeatingKeyRepeats();
  testTheServerCanRepeatItself();
  testLosingTheFocusReleasesEverything();
  testMovingTheFocusReleasesAndForgets();
  testADestroyedSurfaceReleasesItsKeys();
  testRawKeyMessage();

  if (g_failures != 0) {
    std::cerr << g_failures << " check(s) failed\n";
    return EXIT_FAILURE;
  }
  std::cout << "All keyboard_test checks passed.\n";
  return EXIT_SUCCESS;
}
