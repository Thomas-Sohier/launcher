#include "channels.h"
#include "input_router.h"

#include <cstdint>
#include <iostream>
#include <limits>
#include <optional>
#include <span>
#include <string>
#include <vector>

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

struct DecodedError {
  std::string code;
  std::optional<std::string> message;
  CodecValue details;
};

std::optional<CodecValue> decodeSuccessEnvelope(
    std::span<const uint8_t> bytes) {
  if (bytes.size() < 2 || bytes[0] != StandardMethodCodec::kEnvelopeSuccess) {
    return std::nullopt;
  }
  size_t offset = 1;
  auto val = StandardMethodCodec::decodeValue(bytes, offset);
  if (!val.has_value() || offset != bytes.size()) {
    return std::nullopt;
  }
  return val;
}

std::optional<DecodedError> decodeErrorEnvelope(
    std::span<const uint8_t> bytes) {
  if (bytes.size() < 2 || bytes[0] != StandardMethodCodec::kEnvelopeError) {
    return std::nullopt;
  }
  size_t offset = 1;
  auto code = StandardMethodCodec::decodeValue(bytes, offset);
  auto msg = StandardMethodCodec::decodeValue(bytes, offset);
  auto details = StandardMethodCodec::decodeValue(bytes, offset);
  if (!code.has_value() || !code->isString() || !msg.has_value() ||
      (!msg->isNull() && !msg->isString()) || !details.has_value() ||
      offset != bytes.size()) {
    return std::nullopt;
  }
  std::optional<std::string> msg_opt;
  if (msg->isString()) {
    msg_opt = msg->asString();
  }
  return DecodedError{
      .code = code->asString(),
      .message = std::move(msg_opt),
      .details = std::move(*details),
  };
}

class FakeGuideWindowDelegate final : public GuideWindowDelegate {
 public:
  bool supported = true;
  bool above_only = false;
  bool created = false;
  int64_t next_view_id = kGuideViewId;
  int show_count = 0;
  int show_notice_count = 0;
  int hide_count = 0;

  std::optional<int64_t> createGuideView() override {
    if (!supported) {
      return std::nullopt;
    }
    created = true;
    return next_view_id;
  }

  bool aboveApplicationsOnly() override { return above_only; }

  bool showGuide() override {
    if (!created) {
      return false;
    }
    ++show_count;
    return true;
  }

  bool showGuideNotice() override {
    if (!created) {
      return false;
    }
    ++show_notice_count;
    return true;
  }

  void hideGuide() override { ++hide_count; }
};

void testCodecValueRoundTrips() {
  const std::vector<CodecValue> values = {
      CodecValue::null(),
      CodecValue::fromBool(true),
      CodecValue::fromBool(false),
      CodecValue::fromInt32(0),
      CodecValue::fromInt32(42),
      CodecValue::fromInt32(-123456),
      CodecValue::fromInt32(std::numeric_limits<int32_t>::min()),
      CodecValue::fromInt32(std::numeric_limits<int32_t>::max()),
      CodecValue::fromInt64(0),
      CodecValue::fromInt64(0x0123456789ABCDEFLL),
      CodecValue::fromInt64(-9876543210123LL),
      CodecValue::fromInt64(std::numeric_limits<int64_t>::min()),
      CodecValue::fromInt64(std::numeric_limits<int64_t>::max()),
      CodecValue::fromString(""),
      CodecValue::fromString("create"),
      CodecValue::fromString(std::string(253, 'a')),
      CodecValue::fromString(std::string(254, 'b')),
      CodecValue::fromString(std::string(300, 'c')),
      CodecValue::fromString(std::string(65536, 'd')),
  };

  for (const auto& expected : values) {
    std::vector<uint8_t> encoded;
    StandardMethodCodec::encodeValue(expected, encoded);
    size_t offset = 0;
    auto decoded = StandardMethodCodec::decodeValue(encoded, offset);
    CHECK(decoded.has_value());
    if (decoded.has_value()) {
      CHECK(*decoded == expected);
    }
    CHECK(offset == encoded.size());
  }

  // Verify exact varint header sizes for strings.
  std::vector<uint8_t> s253;
  StandardMethodCodec::encodeValue(
      CodecValue::fromString(std::string(253, 'x')), s253);
  CHECK(s253.size() == 1 + 1 + 253);
  CHECK(s253[0] == StandardMethodCodec::kTagString);
  CHECK(s253[1] == 253);

  std::vector<uint8_t> s254;
  StandardMethodCodec::encodeValue(
      CodecValue::fromString(std::string(254, 'x')), s254);
  CHECK(s254.size() == 1 + 3 + 254);
  CHECK(s254[0] == StandardMethodCodec::kTagString);
  CHECK(s254[1] == 254);
  CHECK(s254[2] == 254);
  CHECK(s254[3] == 0);

  std::vector<uint8_t> s300;
  StandardMethodCodec::encodeValue(
      CodecValue::fromString(std::string(300, 'x')), s300);
  CHECK(s300.size() == 1 + 3 + 300);
  CHECK(s300[1] == 254);
  CHECK(s300[2] == (300 & 0xFF));
  CHECK(s300[3] == ((300 >> 8) & 0xFF));

  std::vector<uint8_t> s65536;
  StandardMethodCodec::encodeValue(
      CodecValue::fromString(std::string(65536, 'x')), s65536);
  CHECK(s65536.size() == 1 + 5 + 65536);
  CHECK(s65536[1] == 255);
  CHECK(s65536[2] == 0x00);
  CHECK(s65536[3] == 0x00);
  CHECK(s65536[4] == 0x01);
  CHECK(s65536[5] == 0x00);
}

void testCodecMethodCallAndErrors() {
  const MethodCall call{
      .name = "showNotice",
      .args = CodecValue::fromInt64(1),
  };
  const auto bytes = StandardMethodCodec::encodeMethodCall(call);
  const auto decoded = StandardMethodCodec::decodeMethodCall(bytes);
  CHECK(decoded.has_value());
  if (decoded.has_value()) {
    CHECK(*decoded == call);
  }

  // Exact wire check for empty-arg call: [7, 4, 'h','i','d','e', 0]
  const auto hide_bytes = StandardMethodCodec::encodeMethodCall(
      MethodCall{.name = "hide", .args = CodecValue::null()});
  const std::vector<uint8_t> expected_hide = {7, 4, 'h', 'i', 'd', 'e', 0};
  CHECK(hide_bytes == expected_hide);

  // Success envelope check.
  const auto ok_env =
      StandardMethodCodec::encodeSuccessEnvelope(CodecValue::fromBool(true));
  CHECK(ok_env.size() == 2);
  CHECK(ok_env[0] == 0x00);
  CHECK(ok_env[1] == 0x01);

  // Error envelope check (with null message).
  const auto err_env = StandardMethodCodec::encodeErrorEnvelope(
      "err", std::nullopt, CodecValue::fromInt32(7));
  const auto err = decodeErrorEnvelope(err_env);
  CHECK(err.has_value());
  if (err.has_value()) {
    CHECK(err->code == "err");
    CHECK(!err->message.has_value());
    CHECK(err->details == CodecValue::fromInt32(7));
  }

  // Not implemented is empty buffer.
  CHECK(StandardMethodCodec::encodeNotImplemented().empty());

  // Malformed / truncated payloads must fail cleanly.
  auto tryDecode = [](std::vector<uint8_t> buf) {
    return StandardMethodCodec::decodeMethodCall(buf);
  };
  CHECK(!StandardMethodCodec::decodeMethodCall({}).has_value());
  CHECK(!tryDecode({0, 0}).has_value());                    // non-string name
  CHECK(!tryDecode({7, 4, 'h', 'i'}).has_value());          // truncated string
  CHECK(!tryDecode({7, 1, 'a'}).has_value());               // missing args
  CHECK(!tryDecode({7, 1, 'a', 0, 0}).has_value());         // trailing byte
  CHECK(!tryDecode({7, 1, 'a', 3, 1, 2}).has_value());      // truncated int32
  CHECK(!tryDecode({7, 1, 'a', 4, 1, 2, 3}).has_value());   // truncated int64
  CHECK(!tryDecode({7, 1, 'a', 7, 254, 1}).has_value());    // truncated 16-bit size
  CHECK(!tryDecode({7, 1, 'a', 7, 255, 1, 2}).has_value()); // truncated 32-bit size
  CHECK(!tryDecode({7, 1, 'a', 99}).has_value());           // unknown tag
}

void testGuideWindowChannel() {
  FakeGuideWindowDelegate delegate;
  GuideWindowChannel channel(delegate);

  auto call = [&channel](std::string name) {
    const auto req = StandardMethodCodec::encodeMethodCall(
        MethodCall{.name = std::move(name), .args = CodecValue::null()});
    return channel.handleMessage(req);
  };

  // show and showNotice before create -> error "not-created".
  {
    auto err = decodeErrorEnvelope(call("show"));
    CHECK(err.has_value());
    if (err.has_value()) {
      CHECK(err->code == "not-created");
    }
    err = decodeErrorEnvelope(call("showNotice"));
    CHECK(err.has_value());
    if (err.has_value()) {
      CHECK(err->code == "not-created");
    }
  }

  // create when unsupported -> error "unsupported".
  delegate.supported = false;
  {
    auto err = decodeErrorEnvelope(call("create"));
    CHECK(err.has_value());
    if (err.has_value()) {
      CHECK(err->code == "unsupported");
    }
  }

  // create succeeds -> int64(view_id).
  delegate.supported = true;
  delegate.next_view_id = 42;
  {
    auto ok = decodeSuccessEnvelope(call("create"));
    CHECK(ok.has_value());
    if (ok.has_value()) {
      CHECK(ok->isInt64());
      CHECK(ok->asInt64() == 42);
    }
  }

  // aboveApplicationsOnly reflects delegate.
  delegate.above_only = false;
  {
    auto ok = decodeSuccessEnvelope(call("aboveApplicationsOnly"));
    CHECK(ok.has_value() && ok->isBool() && !ok->asBool());
  }
  delegate.above_only = true;
  {
    auto ok = decodeSuccessEnvelope(call("aboveApplicationsOnly"));
    CHECK(ok.has_value() && ok->isBool() && ok->asBool());
  }

  // show / showNotice / hide after create -> success null.
  {
    auto ok = decodeSuccessEnvelope(call("show"));
    CHECK(ok.has_value() && ok->isNull());
    CHECK(delegate.show_count == 1);

    ok = decodeSuccessEnvelope(call("showNotice"));
    CHECK(ok.has_value() && ok->isNull());
    CHECK(delegate.show_notice_count == 1);

    ok = decodeSuccessEnvelope(call("hide"));
    CHECK(ok.has_value() && ok->isNull());
    CHECK(delegate.hide_count == 1);
  }

  // Unknown method -> not implemented (empty).
  CHECK(call("doesNotExist").empty());

  // Malformed payload -> error envelope "invalid-call".
  {
    const std::vector<uint8_t> bad = {7, 5, 'a'};
    auto err = decodeErrorEnvelope(channel.handleMessage(bad));
    CHECK(err.has_value());
    if (err.has_value()) {
      CHECK(err->code == "invalid-call");
    }
  }
}

void testTouchSequences() {
  InputRouter router;

  // Single touch complete sequence: Add -> Down -> Move -> Up -> Remove.
  auto down = router.touchDown(kGuideViewId, 0, 100.0, 200.0, 1000);
  CHECK(down.size() == 2);
  CHECK(down[0].phase == PointerPhase::kAdd);
  CHECK(down[0].kind == PointerDeviceKind::kTouch);
  CHECK(down[0].view_id == kGuideViewId);
  CHECK(down[0].buttons == 0);
  CHECK(down[1].phase == PointerPhase::kDown);
  CHECK(down[1].view_id == kGuideViewId);
  CHECK(down[1].buttons == kPointerButtonPrimary);
  CHECK(down[0].device_id == down[1].device_id);
  CHECK(router.activeTouchCount() == 1);

  auto move = router.touchMove(0, 150.0, 250.0, 2000);
  CHECK(move.size() == 1);
  CHECK(move[0].phase == PointerPhase::kMove);
  CHECK(move[0].view_id == kGuideViewId);
  CHECK(move[0].x == 150.0 && move[0].y == 250.0);
  CHECK(move[0].buttons == kPointerButtonPrimary);

  // touchUp without coordinates uses last known (150, 250).
  auto up = router.touchUp(0, 3000);
  CHECK(up.size() == 2);
  CHECK(up[0].phase == PointerPhase::kUp);
  CHECK(up[0].x == 150.0 && up[0].y == 250.0);
  CHECK(up[0].buttons == 0);
  CHECK(up[1].phase == PointerPhase::kRemove);
  CHECK(up[1].view_id == kGuideViewId);
  CHECK(router.activeTouchCount() == 0);

  // Move/up on untracked touch are ignored.
  CHECK(router.touchMove(0, 10.0, 20.0, 3500).empty());
  CHECK(router.touchUp(0, 3600).empty());

  // Multi-touch: two fingers on different views remain independent.
  auto f1 = router.touchDown(kMainViewId, 1, 10.0, 20.0, 4000);
  auto f2 = router.touchDown(kGuideViewId, 2, 300.0, 400.0, 4100);
  CHECK(f1.size() == 2 && f2.size() == 2);
  CHECK(f1[0].device_id != f2[0].device_id);
  CHECK(router.activeTouchCount() == 2);

  auto m2 = router.touchMove(2, 320.0, 420.0, 4200);
  CHECK(m2.size() == 1 && m2[0].view_id == kGuideViewId);

  auto cancelled = router.touchCancelAll(5000);
  CHECK(cancelled.size() == 4);
  CHECK(cancelled[0].phase == PointerPhase::kCancel);
  CHECK(cancelled[0].view_id == kMainViewId);
  CHECK(cancelled[1].phase == PointerPhase::kRemove);
  CHECK(cancelled[2].phase == PointerPhase::kCancel);
  CHECK(cancelled[2].view_id == kGuideViewId);
  CHECK(cancelled[3].phase == PointerPhase::kRemove);
  CHECK(router.activeTouchCount() == 0);

  // Duplicate touchDown cancels the stale sequence first.
  CHECK(router.touchDown(kMainViewId, 3, 5.0, 5.0, 6000).size() == 2);
  auto dup = router.touchDown(kGuideViewId, 3, 50.0, 60.0, 6100);
  CHECK(dup.size() == 4);
  CHECK(dup[0].phase == PointerPhase::kCancel && dup[0].view_id == kMainViewId);
  CHECK(dup[1].phase == PointerPhase::kRemove && dup[1].view_id == kMainViewId);
  CHECK(dup[2].phase == PointerPhase::kAdd && dup[2].view_id == kGuideViewId);
  CHECK(dup[3].phase == PointerPhase::kDown && dup[3].view_id == kGuideViewId);
  CHECK(router.activeTouchCount() == 1);
}

void testMouseSequences() {
  InputRouter router;

  // Hover -> Down -> Move (drag) -> Secondary Down (Move) -> Primary Up (Move) -> Secondary Up (Up).
  auto enter = router.pointerEnter(kMainViewId, 10.0, 20.0, 100);
  CHECK(enter.size() == 2);
  CHECK(enter[0].phase == PointerPhase::kAdd);
  CHECK(enter[0].kind == PointerDeviceKind::kMouse);
  CHECK(enter[1].phase == PointerPhase::kHover);
  CHECK(enter[1].buttons == 0);

  auto hover = router.pointerMotion(kMainViewId, 20.0, 30.0, 200);
  CHECK(hover.size() == 1 && hover[0].phase == PointerPhase::kHover);

  auto down = router.pointerButton(kMainViewId, kPointerButtonPrimary, true,
                                   20.0, 30.0, 300);
  CHECK(down.size() == 1);
  CHECK(down[0].phase == PointerPhase::kDown);
  CHECK(down[0].buttons == kPointerButtonPrimary);

  auto drag = router.pointerMotion(kMainViewId, 50.0, 60.0, 400);
  CHECK(drag.size() == 1);
  CHECK(drag[0].phase == PointerPhase::kMove);
  CHECK(drag[0].buttons == kPointerButtonPrimary);

  auto down2 = router.pointerButton(kMainViewId, kPointerButtonSecondary, true,
                                    50.0, 60.0, 500);
  CHECK(down2.size() == 1);
  CHECK(down2[0].phase == PointerPhase::kMove);
  CHECK(down2[0].buttons == (kPointerButtonPrimary | kPointerButtonSecondary));

  auto up1 = router.pointerButton(kMainViewId, kPointerButtonPrimary, false,
                                  50.0, 60.0, 600);
  CHECK(up1.size() == 1);
  CHECK(up1[0].phase == PointerPhase::kMove);
  CHECK(up1[0].buttons == kPointerButtonSecondary);

  auto up2 = router.pointerButton(kMainViewId, kPointerButtonSecondary, false,
                                  50.0, 60.0, 700);
  CHECK(up2.size() == 1);
  CHECK(up2[0].phase == PointerPhase::kUp);
  CHECK(up2[0].buttons == 0);

  // Moving to another view while idle removes from old and adds to new.
  auto switch_view = router.pointerMotion(kGuideViewId, 5.0, 5.0, 800);
  CHECK(switch_view.size() == 3);
  CHECK(switch_view[0].phase == PointerPhase::kRemove);
  CHECK(switch_view[0].view_id == kMainViewId);
  CHECK(switch_view[1].phase == PointerPhase::kAdd);
  CHECK(switch_view[1].view_id == kGuideViewId);
  CHECK(switch_view[2].phase == PointerPhase::kHover);
  CHECK(switch_view[2].view_id == kGuideViewId);

  // Leaving while dragging emits Cancel then Remove.
  CHECK(router.pointerButton(kGuideViewId, kPointerButtonPrimary, true,
                             5.0, 5.0, 900).size() == 1);
  auto leave = router.pointerLeave(1000);
  CHECK(leave.size() == 2);
  CHECK(leave[0].phase == PointerPhase::kCancel);
  CHECK(leave[1].phase == PointerPhase::kRemove);
  CHECK(!router.isMouseAdded());
  CHECK(router.mouseButtons() == 0);
}

void testKeyboardMapping() {
  InputRouter router;

  // Navigation keys used by NavigationInputRegion.
  const auto up = router.translateEvdevKey(kMainViewId, 103, KeyPhase::kDown, 1);
  CHECK(up.has_value());
  CHECK(up->physical_key == 0x00070052ULL);
  CHECK(up->logical_key == 0x00100000304ULL);
  CHECK(up->character.empty());

  const auto down = router.translateEvdevKey(kMainViewId, 108, KeyPhase::kDown, 2);
  CHECK(down.has_value());
  CHECK(down->physical_key == 0x00070051ULL);
  CHECK(down->logical_key == 0x00100000301ULL);

  const auto left = router.translateEvdevKey(kMainViewId, 105, KeyPhase::kDown, 3);
  CHECK(left.has_value());
  CHECK(left->physical_key == 0x00070050ULL);
  CHECK(left->logical_key == 0x00100000302ULL);

  const auto right = router.translateEvdevKey(kMainViewId, 106, KeyPhase::kDown, 4);
  CHECK(right.has_value());
  CHECK(right->physical_key == 0x0007004fULL);
  CHECK(right->logical_key == 0x00100000303ULL);

  const auto enter = router.translateEvdevKey(kGuideViewId, 28, KeyPhase::kDown, 5);
  CHECK(enter.has_value());
  CHECK(enter->view_id == kGuideViewId);
  CHECK(enter->physical_key == 0x00070028ULL);
  CHECK(enter->logical_key == 0x0010000000dULL);

  const auto kp_enter = router.translateEvdevKey(kMainViewId, 96, KeyPhase::kDown, 6);
  CHECK(kp_enter.has_value());
  CHECK(kp_enter->physical_key == 0x00070058ULL);
  CHECK(kp_enter->logical_key == 0x0020000020dULL);

  const auto esc = router.translateEvdevKey(kMainViewId, 1, KeyPhase::kDown, 7);
  CHECK(esc.has_value());
  CHECK(esc->physical_key == 0x00070029ULL);
  CHECK(esc->logical_key == 0x0010000001bULL);

  const auto backspace = router.translateEvdevKey(kMainViewId, 14, KeyPhase::kDown, 8);
  CHECK(backspace.has_value());
  CHECK(backspace->physical_key == 0x0007002aULL);
  CHECK(backspace->logical_key == 0x00100000008ULL);

  const auto page_up = router.translateEvdevKey(kMainViewId, 104, KeyPhase::kDown, 9);
  CHECK(page_up.has_value());
  CHECK(page_up->physical_key == 0x0007004bULL);
  CHECK(page_up->logical_key == 0x00100000308ULL);

  const auto page_down = router.translateEvdevKey(kMainViewId, 109, KeyPhase::kDown, 10);
  CHECK(page_down.has_value());
  CHECK(page_down->physical_key == 0x0007004eULL);
  CHECK(page_down->logical_key == 0x00100000307ULL);

  const auto key_x = router.translateEvdevKey(kMainViewId, 45, KeyPhase::kDown, 11);
  CHECK(key_x.has_value());
  CHECK(key_x->physical_key == 0x0007001bULL);
  CHECK(key_x->logical_key == static_cast<uint64_t>('x'));
  CHECK(key_x->character == "x");

  const auto key_y = router.translateEvdevKey(kMainViewId, 21, KeyPhase::kDown, 12,
                                              std::nullopt, true);
  CHECK(key_y.has_value());
  CHECK(key_y->physical_key == 0x0007001cULL);
  CHECK(key_y->logical_key == static_cast<uint64_t>('y'));
  CHECK(key_y->character == "Y");

  // Explicit character override (from xkbcommon) and key-up suppresses text.
  const auto key_up_x = router.translateEvdevKey(kMainViewId, 45, KeyPhase::kUp, 13, "x");
  CHECK(key_up_x.has_value() && key_up_x->character.empty());

  const auto custom_char =
      router.translateEvdevKey(kMainViewId, 30, KeyPhase::kDown, 14, "é");
  CHECK(custom_char.has_value() && custom_char->character == "é");

  const auto suppressed =
      router.translateEvdevKey(kMainViewId, 30, KeyPhase::kDown, 15, "");
  CHECK(suppressed.has_value() && suppressed->character.empty());

  // Space & F1 & minus.
  const auto space = router.translateEvdevKey(kMainViewId, 57, KeyPhase::kDown, 16);
  CHECK(space.has_value() && space->physical_key == 0x0007002cULL &&
        space->logical_key == 0x20ULL && space->character == " ");

  const auto f1 = router.translateEvdevKey(kMainViewId, 59, KeyPhase::kDown, 17);
  CHECK(f1.has_value() && f1->physical_key == 0x0007003aULL &&
        f1->logical_key == 0x00100000801ULL);

  // Unknown keycode.
  CHECK(!router.translateEvdevKey(kMainViewId, 9999, KeyPhase::kDown, 18).has_value());
}

}  // namespace

int main() {
  testCodecValueRoundTrips();
  testCodecMethodCallAndErrors();
  testGuideWindowChannel();
  testTouchSequences();
  testMouseSequences();
  testKeyboardMapping();

  if (g_failures > 0) {
    std::cerr << g_failures << " test check(s) failed.\n";
    return 1;
  }
  std::cout << "channels_input_test: all checks passed.\n";
  return 0;
}
