#undef NDEBUG
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <vector>

#include "osd_wayland.h"

namespace {

using switch_launcher::daemon::OsdDimensions;
using switch_launcher::daemon::OsdKind;
using switch_launcher::daemon::OsdPlacement;
using switch_launcher::daemon::OsdRequest;
using switch_launcher::daemon::OsdSurfaceState;
using switch_launcher::daemon::OsdTimerState;
using switch_launcher::daemon::osdDimensionsFor;
using switch_launcher::daemon::renderOsdToBuffer;

struct PixelCounts {
  size_t non_zero = 0;
  size_t cyan_like = 0;
  size_t red_like = 0;
};

PixelCounts inspectBuffer(const std::vector<uint8_t>& buf,
                          int width,
                          int height,
                          int stride) {
  PixelCounts counts;
  for (int y = 0; y < height; ++y) {
    const uint8_t* row = buf.data() + static_cast<size_t>(y) * stride;
    for (int x = 0; x < width; ++x) {
      // Cairo ARGB32 on little-endian stores B, G, R, A in memory.
      const uint8_t b = row[x * 4 + 0];
      const uint8_t g = row[x * 4 + 1];
      const uint8_t r = row[x * 4 + 2];
      const uint8_t a = row[x * 4 + 3];
      if (a > 0) {
        ++counts.non_zero;
      }
      if (a > 128 && b > 180 && g > 150 && r < 80) {
        ++counts.cyan_like;
      }
      if (a > 128 && r > 160 && g < 120 && b < 100) {
        ++counts.red_like;
      }
    }
  }
  return counts;
}

void testOsdTimerStateDefaults() {
  OsdTimerState state;
  assert(!state.active());
  assert(!state.current().has_value());
  assert(state.remainingMs(0) == 0);
  assert(!state.tick(1000));

  // Volume: top-left, 1500 ms default.
  OsdRequest vol;
  vol.kind = OsdKind::kVolume;
  vol.level = 45;
  state.show(vol, 1000);
  assert(state.active());
  assert(state.placement() == OsdPlacement::kTopLeft);
  assert(state.durationMs() == 1500);
  assert(state.expiresAtMs() == 2500);
  assert(state.remainingMs(1500) == 1000);
  assert(!state.tick(2499));
  assert(state.active());
  assert(state.tick(2500));
  assert(!state.active());
  assert(!state.current().has_value());
  // Calling tick again after expiration returns false.
  assert(!state.tick(3000));

  // Brightness: top-left, 1500 ms default.
  OsdRequest bright;
  bright.kind = OsdKind::kBrightness;
  bright.level = 80;
  state.show(bright, 5000);
  assert(state.placement() == OsdPlacement::kTopLeft);
  assert(state.durationMs() == 1500);
  assert(state.expiresAtMs() == 6500);

  // Replacement resets timer and switches placement cleanly.
  OsdRequest battery;
  battery.kind = OsdKind::kBattery;
  battery.level = 11;
  battery.text = "Low battery: 11%";
  state.show(battery, 5200);
  assert(state.active());
  assert(state.placement() == OsdPlacement::kBottomCenter);
  assert(state.durationMs() == 4000);
  assert(state.expiresAtMs() == 9200);
  assert(state.current().has_value());
  assert(state.current()->kind == OsdKind::kBattery);
  assert(!state.tick(6500));
  assert(state.tick(9200));
  assert(!state.active());

  // Toast: bottom-center, 4000 ms default + explicit custom duration.
  OsdRequest toast;
  toast.kind = OsdKind::kToast;
  toast.text = "Profile saved";
  state.show(toast, 100);
  assert(state.placement() == OsdPlacement::kBottomCenter);
  assert(state.durationMs() == 4000);

  toast.duration_ms = 2200;
  state.show(toast, 200);
  assert(state.durationMs() == 2200);
  assert(state.expiresAtMs() == 2400);

  state.hide();
  assert(!state.active());
  assert(state.remainingMs(500) == 0);
}

void testOsdSurfaceStateProtocolSafety() {
  OsdSurfaceState gate;
  // Never commit before initial configure + ack_configure.
  gate.onSurfaceCreated();
  assert(!gate.configured());
  assert(!gate.pendingCommit());
  assert(!gate.requestCommit());
  assert(gate.pendingCommit());

  // First configure ack flushes the deferred buffer commit.
  assert(gate.onConfigureAcked());
  assert(gate.configured());
  gate.onBufferCommitted();
  assert(!gate.pendingCommit());

  // Subsequent show while still mapped & configured can commit immediately.
  assert(gate.requestCommit());
  gate.onBufferCommitted();
  assert(!gate.pendingCommit());

  // Compositor-initiated reconfigure without a pending buffer does not trigger
  // an unsolicited commit.
  assert(!gate.onConfigureAcked());
  assert(gate.configured());

  // Hide / unmap / destroy MUST clear configured state so re-show waits for a
  // fresh configure + ack_configure handshake.
  gate.onUnmapped();
  assert(!gate.configured());
  assert(!gate.pendingCommit());
  assert(!gate.requestCommit());
  assert(gate.pendingCommit());
  assert(gate.onConfigureAcked());
  gate.onBufferCommitted();

  // Hide before configure arrives cancels the deferred commit.
  gate.onSurfaceCreated();
  assert(!gate.requestCommit());
  gate.onUnmapped();
  assert(!gate.pendingCommit());
  assert(!gate.onConfigureAcked());
}

void testRenderOsdToBuffer() {
  // Invalid parameter guards.
  OsdRequest vol;
  vol.kind = OsdKind::kVolume;
  vol.level = 45;
  assert(!renderOsdToBuffer(vol, nullptr, 100, 50, 400));
  std::vector<uint8_t> small(64, 0);
  assert(!renderOsdToBuffer(vol, small.data(), 0, 50, 400));
  assert(!renderOsdToBuffer(vol, small.data(), 10, 10, 20));

#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  // Volume (cyan progress bar + corner transparency).
  {
    const OsdDimensions dims = osdDimensionsFor(vol);
    const int stride = dims.width * 4;
    std::vector<uint8_t> buf(static_cast<size_t>(stride) * dims.height, 0xAA);
    assert(renderOsdToBuffer(vol, buf.data(), dims.width, dims.height, stride));
    const PixelCounts counts =
        inspectBuffer(buf, dims.width, dims.height, stride);
    assert(counts.non_zero > 5000);
    assert(counts.cyan_like > 200);
    // Top-left corner pixel stays transparent because of rounded background.
    assert(buf[3] == 0);
  }

  // Brightness.
  {
    OsdRequest req;
    req.kind = OsdKind::kBrightness;
    req.level = 72;
    const OsdDimensions dims = osdDimensionsFor(req);
    const int stride = dims.width * 4;
    std::vector<uint8_t> buf(static_cast<size_t>(stride) * dims.height, 0);
    assert(renderOsdToBuffer(req, buf.data(), dims.width, dims.height, stride));
    const PixelCounts counts =
        inspectBuffer(buf, dims.width, dims.height, stride);
    assert(counts.non_zero > 5000);
    assert(counts.cyan_like > 300);
  }

  // Battery alert (red accent strip & border).
  {
    OsdRequest req;
    req.kind = OsdKind::kBattery;
    req.level = 12;
    req.text = "Low battery: 12%";
    const OsdDimensions dims = osdDimensionsFor(req);
    const int stride = dims.width * 4;
    std::vector<uint8_t> buf(static_cast<size_t>(stride) * dims.height, 0);
    assert(renderOsdToBuffer(req, buf.data(), dims.width, dims.height, stride));
    const PixelCounts counts =
        inspectBuffer(buf, dims.width, dims.height, stride);
    assert(counts.non_zero > 5000);
    assert(counts.red_like > 200);
  }

  // Toast notification (cyan accent strip).
  {
    OsdRequest req;
    req.kind = OsdKind::kToast;
    req.text = "Controller reconnected to player 1 with a very long status message";
    const OsdDimensions dims = osdDimensionsFor(req);
    const int stride = dims.width * 4;
    std::vector<uint8_t> buf(static_cast<size_t>(stride) * dims.height, 0);
    assert(renderOsdToBuffer(req, buf.data(), dims.width, dims.height, stride));
    const PixelCounts counts =
        inspectBuffer(buf, dims.width, dims.height, stride);
    assert(counts.non_zero > 5000);
    assert(counts.cyan_like > 50);
  }
#else
  std::puts("SKIP: renderOsdToBuffer pixel checks (built without Cairo/Wayland)");
#endif
}

}  // namespace

int main() {
  testOsdTimerStateDefaults();
  testOsdSurfaceStateProtocolSafety();
  testRenderOsdToBuffer();
  std::puts("osd_test: all assertions passed");
  return 0;
}
