#undef NDEBUG
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <span>
#include <string>
#include <vector>

#include "compositor_gamescope.h"
#include "compositor_sway.h"
#include "input_global.h"

namespace {

using switch_launcher::daemon::DaemonNavEvent;
using switch_launcher::daemon::DaemonNavKey;
using switch_launcher::daemon::EvdevInputBackend;
using switch_launcher::daemon::GamescopeAppIdAllocator;
using switch_launcher::daemon::GamescopeCompositorBackend;
using switch_launcher::daemon::InputIsolationController;
using switch_launcher::daemon::InputIsolationState;
using switch_launcher::daemon::SwayCompositorBackend;
using switch_launcher::daemon::SwayDecodeStatus;
namespace SwayMsgType = switch_launcher::daemon::SwayMsgType;
using switch_launcher::daemon::daemonNavKeyName;
using switch_launcher::daemon::decodeSwayIpcFrame;
using switch_launcher::daemon::encodeSwayIpcFrame;
using switch_launcher::daemon::kLastAppId;
using switch_launcher::daemon::kLauncherAppId;
using switch_launcher::daemon::kSwayEventBit;
using switch_launcher::daemon::kSwayWindowEventType;

void testGamescopeAllocator() {
  GamescopeAppIdAllocator alloc;

  // Multi-XWayland qualification round-trip.
  const int64_t w0 = GamescopeAppIdAllocator::qualify(0, 0x00400001u);
  const int64_t w1 = GamescopeAppIdAllocator::qualify(1, 0x00400001u);
  assert(w0 != w1);
  assert(GamescopeAppIdAllocator::sessionOf(w0) == 0);
  assert(GamescopeAppIdAllocator::xidOf(w0) == 0x00400001u);
  assert(GamescopeAppIdAllocator::sessionOf(w1) == 1);
  assert(GamescopeAppIdAllocator::xidOf(w1) == 0x00400001u);

  // Allocation starts right after launcher appid and does not reserve until
  // assigned.
  const auto a1 = alloc.allocate();
  assert(a1.has_value());
  assert(*a1 == kLauncherAppId + 1);
  alloc.assign(w0, *a1);

  const auto a2 = alloc.allocate();
  assert(a2.has_value());
  assert(*a2 == kLauncherAppId + 2);
  alloc.assign(w1, *a2);

  assert(alloc.get(w0) == *a1);
  assert(alloc.get(w1) == *a2);
  assert(alloc.windowOf(*a1) == w0);
  assert(alloc.windowOf(*a2) == w1);
  assert(alloc.size() == 2);

  // Shared appid returns the most recently assigned window.
  const int64_t w2 = GamescopeAppIdAllocator::qualify(0, 0x00400002u);
  alloc.assign(w2, *a1);
  assert(alloc.windowOf(*a1) == w2);

  // Removing w2 falls back to w0.
  alloc.remove(w2);
  assert(alloc.windowOf(*a1) == w0);

  // Removing w0 frees its appid for reuse after wrap-around.
  alloc.remove(w0);
  assert(!alloc.get(w0).has_value());
  assert(!alloc.windowOf(*a1).has_value());
  assert(alloc.size() == 1);

  GamescopeAppIdAllocator wrap(kLastAppId);
  const auto last = wrap.allocate();
  assert(last.has_value() && *last == kLastAppId);
  wrap.assign(w0, *last);
  const auto first = wrap.allocate();
  assert(first.has_value() && *first == kLauncherAppId + 1);
  assert(kLauncherAppId == 0x7F000000u);
}

void testSwayIpcFraming() {
  const std::string payload = R"(["window"])";
  const auto frame = encodeSwayIpcFrame(SwayMsgType::kSubscribe, payload);
  assert(frame.size() == 14 + payload.size());

  // Round-trip.
  size_t consumed = 0;
  SwayDecodeStatus status = SwayDecodeStatus::kIncomplete;
  auto decoded = decodeSwayIpcFrame(frame, consumed, &status);
  assert(decoded.has_value());
  assert(status == SwayDecodeStatus::kOk);
  assert(consumed == frame.size());
  assert(decoded->type == SwayMsgType::kSubscribe);
  assert(!decoded->isEvent());
  assert(decoded->payload == payload);

  // Partial / fragmented frames.
  for (size_t cut = 0; cut < frame.size(); ++cut) {
    size_t part_consumed = 999;
    SwayDecodeStatus part_status = SwayDecodeStatus::kOk;
    auto partial = decodeSwayIpcFrame(
        std::span<const uint8_t>(frame.data(), cut), part_consumed,
        &part_status);
    assert(!partial.has_value());
    assert(part_consumed == 0);
    assert(part_status == SwayDecodeStatus::kIncomplete);
  }

  // Coalesced frames (two frames back-to-back, including an event frame).
  const std::string ev_payload = R"({"change":"new","container":{"id":42}})";
  const auto ev_frame =
      encodeSwayIpcFrame(kSwayEventBit | kSwayWindowEventType, ev_payload);
  std::vector<uint8_t> stream = frame;
  stream.insert(stream.end(), ev_frame.begin(), ev_frame.end());

  size_t c1 = 0;
  auto f1 = decodeSwayIpcFrame(stream, c1);
  assert(f1.has_value() && c1 == frame.size());

  size_t c2 = 0;
  auto f2 = decodeSwayIpcFrame(
      std::span<const uint8_t>(stream.data() + c1, stream.size() - c1), c2);
  assert(f2.has_value() && c2 == ev_frame.size());
  assert(f2->isEvent());
  assert(f2->eventType() == kSwayWindowEventType);
  assert(f2->payload == ev_payload);

  // Invalid magic.
  std::vector<uint8_t> bad = frame;
  bad[0] = 'X';
  size_t bad_consumed = 123;
  SwayDecodeStatus bad_status = SwayDecodeStatus::kOk;
  auto bad_decoded = decodeSwayIpcFrame(bad, bad_consumed, &bad_status);
  assert(!bad_decoded.has_value());
  assert(bad_consumed == 0);
  assert(bad_status == SwayDecodeStatus::kInvalidMagic);
}

void testInputIsolationAndGating() {
  InputIsolationController ctrl;
  assert(ctrl.state() == InputIsolationState::kReleased);
  assert(ctrl.generation() == 0);
  assert(!ctrl.frontendActive());
  assert(ctrl.isNeutral());

  // Wire name sanity.
  assert(daemonNavKeyName(DaemonNavKey::kQuickMenu) == "quickMenu");
  assert(daemonNavKeyName(DaemonNavKey::kVolumeUp) == "volumeUp");
  assert(daemonNavKeyName(DaemonNavKey::kPower) == "power");

  // Strict gating while a game is running (frontend_active == false).
  int emitted = 0;
  auto emit = [&emitted](const DaemonNavEvent&) { ++emitted; };
  assert(!ctrl.routeNavEvent({DaemonNavKey::kA, true}).has_value());
  assert(!ctrl.dispatchNavEvent({DaemonNavKey::kUp, true}, emit));
  assert(emitted == 0);

  // Cannot complete acquisition while a key or axis is active.
  ctrl.setKeyState(10, true);
  assert(!ctrl.isNeutral());
  assert(ctrl.beginAcquire().ok);
  assert(ctrl.state() == InputIsolationState::kAcquiring);
  assert(!ctrl.completeAcquire().ok);
  assert(ctrl.state() == InputIsolationState::kAcquiring);
  assert(ctrl.generation() == 0);

  ctrl.setKeyState(10, false);
  ctrl.setAxisState(1, -1);
  assert(!ctrl.isNeutral());
  assert(!ctrl.completeAcquire().ok);

  ctrl.setAxisState(1, 0);
  assert(ctrl.isNeutral());
  const auto acq1 = ctrl.completeAcquire();
  assert(acq1.ok);
  assert(acq1.generation == 1);
  assert(ctrl.state() == InputIsolationState::kAcquired);

  // Relay works only when frontend_active == true.
  ctrl.setFrontendActive(true);
  auto routed = ctrl.routeNavEvent({DaemonNavKey::kB, true});
  assert(routed.has_value());
  assert(routed->key == DaemonNavKey::kB && routed->is_down);
  assert(ctrl.dispatchNavEvent({DaemonNavKey::kRight, false}, emit));
  assert(emitted == 1);

  // Stale generation cannot release.
  assert(!ctrl.beginRelease(0).ok);
  assert(ctrl.state() == InputIsolationState::kAcquired);

  // Release waits for neutral inputs.
  ctrl.setKeyState(42, true);
  assert(ctrl.beginRelease(1).ok);
  assert(ctrl.state() == InputIsolationState::kReleasing);
  assert(!ctrl.completeRelease().ok);
  assert(ctrl.state() == InputIsolationState::kReleasing);

  ctrl.setKeyState(42, false);
  const auto rel1 = ctrl.completeRelease();
  assert(rel1.ok);
  assert(rel1.generation == 1);
  assert(ctrl.state() == InputIsolationState::kReleased);

  // Second acquisition increments generation monotonically.
  ctrl.setFrontendActive(false);
  assert(ctrl.beginAcquire().ok);
  const auto acq2 = ctrl.completeAcquire();
  assert(acq2.ok && acq2.generation == 2);
  assert(!ctrl.dispatchNavEvent({DaemonNavKey::kA, true}, emit));
  assert(emitted == 1);
}

void testLinkAllBackends() {
  // Ensures full compilation & linking of all three backend implementations.
  GamescopeCompositorBackend gamescope;
  assert(gamescope.pollFds().empty());
  assert(gamescope.wakeDisplay());

  SwayCompositorBackend sway;
  assert(sway.pollFds().empty());

  EvdevInputBackend evdev;
  assert(evdev.pollFds().empty());
  assert(!evdev.frontendActive());
}

}  // namespace

int main() {
  testGamescopeAllocator();
  testSwayIpcFraming();
  testInputIsolationAndGating();
  testLinkAllBackends();
  std::puts("compositor_input_test: PASS");
  return 0;
}
