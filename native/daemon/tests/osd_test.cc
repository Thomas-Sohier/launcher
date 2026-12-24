#undef NDEBUG
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <variant>
#include <vector>

#include <poll.h>
#include <sys/timerfd.h>
#include <unistd.h>

#include "osd_wayland.h"

namespace {

using namespace switch_launcher::daemon;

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

void testPlacementAndDuration() {
  OsdRequest request;
  for (const OsdKind kind : {OsdKind::kVolume, OsdKind::kBrightness}) {
    request.kind = kind;
    assert(osdPlacementFor(kind) == OsdPlacement::kTopLeft);
    assert(osdDurationMs(request) == 1500);
  }
  for (const OsdKind kind : {OsdKind::kBattery, OsdKind::kToast,
                             OsdKind::kInfo, OsdKind::kError}) {
    request.kind = kind;
    assert(osdPlacementFor(kind) == OsdPlacement::kBottomCenter);
    assert(osdDurationMs(request) == 4000);
  }
  request.duration_ms = 2200;
  assert(osdDurationMs(request) == 2200);
  request.duration_ms = 0;
  assert(osdDurationMs(request) == 4000);
  request.duration_ms = 1;
  assert(osdDurationMs(request) == 100);
  request.duration_ms = 3600000;
  assert(osdDurationMs(request) == 60000);
}

// Whether [fd] becomes readable within [timeout_ms].
bool readable(int fd, int timeout_ms) {
  pollfd pfd{fd, POLLIN, 0};
  return poll(&pfd, 1, timeout_ms) == 1;
}

// The only expiry path of the OSD: WaylandOsd hides when this timer elapses.
void testExpiryTimer() {
  const int fd = timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);
  assert(fd >= 0);
  assert(!takeOsdExpiry(fd));

  assert(armOsdTimer(fd, 1));
  assert(readable(fd, 1000));
  assert(takeOsdExpiry(fd));
  assert(!takeOsdExpiry(fd));  // Once only.

  // A new request replaces the pending expiry, even an elapsed one.
  assert(armOsdTimer(fd, 1));
  assert(readable(fd, 1000));
  assert(armOsdTimer(fd, 60000));
  assert(!takeOsdExpiry(fd));

  assert(armOsdTimer(fd, 1));
  assert(armOsdTimer(fd, 0));  // Hidden before expiry.
  assert(!readable(fd, 20));
  assert(!takeOsdExpiry(fd));
  close(fd);
}

void testSurfaceStates() {
  OsdState state;
  assert(std::holds_alternative<OsdHidden>(state));
  assert(osdSurfaceOf(state) == nullptr);
  // A stray configure does not reveal anything.
  assert(!acknowledgeConfigure(state));
  assert(std::holds_alternative<OsdHidden>(state));

  // The first configure commits the awaiting buffer.
  state = OsdAwaitingConfigure{OsdSurface{.width = 340, .height = 64}};
  assert(osdSurfaceOf(state)->width == 340);
  assert(acknowledgeConfigure(state));
  assert(std::holds_alternative<OsdReady>(state));
  assert(osdSurfaceOf(state)->height == 64);

  // A reconfigure does not trigger an unsolicited commit.
  assert(!acknowledgeConfigure(state));
  assert(std::holds_alternative<OsdReady>(state));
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
  testPlacementAndDuration();
  testExpiryTimer();
  testSurfaceStates();
  testRenderOsdToBuffer();
  std::puts("osd_test: all assertions passed");
  return 0;
}
