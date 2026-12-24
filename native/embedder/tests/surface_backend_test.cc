#include "surface_backend.h"
#include "wayland_backend.h"
#include "x11_egl_backend.h"

#include <cstdlib>
#include <iostream>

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

void testTrackerMainView() {
  SurfaceViewTracker tracker;
  CHECK(tracker.registerView(kMainViewId, SurfaceRole::kMain,
                             SurfaceSize{1280, 720, 1.0}));
  // Duplicate ID must be rejected.
  CHECK(!tracker.registerView(kMainViewId, SurfaceRole::kMain));

  CHECK(tracker.find(kMainViewId) != nullptr);
  CHECK(tracker.mode(kMainViewId) != SurfaceMode::kHidden);
  CHECK(tracker.mode(kMainViewId) == SurfaceMode::kInteractive);
  CHECK(tracker.mode(kMainViewId) != SurfaceMode::kNotice);
  // Not configured yet => not mapped, should not present.
  CHECK(!tracker.find(kMainViewId)->mapped);
  CHECK(!tracker.shouldPresent(kMainViewId));

  CHECK(tracker.setConfigured(kMainViewId, SurfaceSize{2560, 1600, 2.0}));
  CHECK(tracker.find(kMainViewId)->configured);
  CHECK(tracker.find(kMainViewId)->mapped);
  CHECK(tracker.shouldPresent(kMainViewId));
  CHECK(tracker.size(kMainViewId) == (SurfaceSize{2560, 1600, 2.0}));
  CHECK(tracker.size(kMainViewId).physicalWidth() == 5120);
  CHECK(tracker.size(kMainViewId).physicalHeight() == 3200);

  // Hiding stops presenting and unmaps immediately.
  CHECK(tracker.setMode(kMainViewId, SurfaceMode::kHidden));
  CHECK(tracker.mode(kMainViewId) == SurfaceMode::kHidden);
  CHECK(!tracker.find(kMainViewId)->mapped);
  CHECK(!tracker.shouldPresent(kMainViewId));

  // Idempotent mode change returns false.
  CHECK(!tracker.setMode(kMainViewId, SurfaceMode::kHidden));
}

void testTrackerGuideViewLifecycle() {
  SurfaceViewTracker tracker;
  CHECK(tracker.registerView(kGuideViewId, SurfaceRole::kGuide,
                             SurfaceSize{2560, 1600, 1.0}));
  // Guide always starts hidden.
  CHECK(tracker.mode(kGuideViewId) == SurfaceMode::kHidden);
  CHECK(tracker.mode(kGuideViewId) == SurfaceMode::kHidden);
  CHECK(!tracker.shouldPresent(kGuideViewId));
  CHECK(!tracker.find(kGuideViewId)->mapped);

  // Configure while hidden: still unmapped and zero frames allowed.
  CHECK(tracker.setConfigured(kGuideViewId, SurfaceSize{2560, 1600, 1.0}));
  CHECK(tracker.find(kGuideViewId)->configured);
  CHECK(!tracker.find(kGuideViewId)->mapped);
  CHECK(!tracker.shouldPresent(kGuideViewId));

  // Show interactive before first frame: presenting is allowed so Flutter can
  // draw the first frame, but mapped stays false until markFirstFrame().
  CHECK(tracker.setMode(kGuideViewId, SurfaceMode::kInteractive));
  CHECK(tracker.mode(kGuideViewId) != SurfaceMode::kHidden);
  CHECK(tracker.mode(kGuideViewId) == SurfaceMode::kInteractive);
  CHECK(tracker.mode(kGuideViewId) != SurfaceMode::kNotice);
  CHECK(tracker.shouldPresent(kGuideViewId));
  CHECK(!tracker.find(kGuideViewId)->mapped);

  // First frame transitions Guide to mapped.
  CHECK(tracker.markFirstFrame(kGuideViewId));
  CHECK(tracker.find(kGuideViewId)->mapped);
  CHECK(!tracker.markFirstFrame(kGuideViewId));

  // Hide unmaps immediately and stops presenting.
  CHECK(tracker.setMode(kGuideViewId, SurfaceMode::kHidden));
  CHECK(!tracker.find(kGuideViewId)->mapped);
  CHECK(!tracker.shouldPresent(kGuideViewId));

  // Subsequent showNotice maps immediately because first frame already arrived.
  CHECK(tracker.setMode(kGuideViewId, SurfaceMode::kNotice));
  CHECK(tracker.mode(kGuideViewId) != SurfaceMode::kHidden);
  CHECK(tracker.mode(kGuideViewId) == SurfaceMode::kNotice);
  CHECK(tracker.mode(kGuideViewId) != SurfaceMode::kInteractive);
  CHECK(tracker.find(kGuideViewId)->mapped);
  CHECK(tracker.shouldPresent(kGuideViewId));
}

void testTrackerResizeValidation() {
  SurfaceViewTracker tracker;
  CHECK(tracker.registerView(kMainViewId, SurfaceRole::kMain,
                             SurfaceSize{1280, 720, 1.5}));
  CHECK(tracker.setConfigured(kMainViewId));

  // Invalid dimensions are ignored.
  CHECK(!tracker.setConfigured(kMainViewId, SurfaceSize{0, 720, 1.5}));
  CHECK(!tracker.setConfigured(kMainViewId, SurfaceSize{1280, -1, 1.5}));
  CHECK(tracker.size(kMainViewId) == (SurfaceSize{1280, 720, 1.5}));

  // Zero pixel ratio preserves the existing valid ratio.
  CHECK(tracker.setConfigured(kMainViewId, SurfaceSize{1920, 1080, 0.0}));
  CHECK(tracker.size(kMainViewId) == (SurfaceSize{1920, 1080, 1.5}));

  // Valid pixel ratio update.
  CHECK(tracker.setPixelRatio(kMainViewId, 2.0));
  CHECK(!tracker.setPixelRatio(kMainViewId, 2.0));
  CHECK(!tracker.setPixelRatio(kMainViewId, 0.0));
  CHECK(tracker.size(kMainViewId).pixel_ratio == 2.0);
}

void testConcreteBackendsLinkAndSafeDefaults() {
  WaylandBackend wl;
  CHECK(wl.pollFds().empty());
  CHECK(!wl.makeCurrent(kMainViewId));
  CHECK(!wl.present(kMainViewId));
  CHECK(wl.clearCurrent());

  X11EglBackend x11;
  CHECK(x11.pollFds().empty());
  CHECK(!x11.makeCurrent(kMainViewId));
  CHECK(!x11.present(kMainViewId));
  CHECK(x11.clearCurrent());
}

}  // namespace

int main() {
  testTrackerMainView();
  testTrackerGuideViewLifecycle();
  testTrackerResizeValidation();
  testConcreteBackendsLinkAndSafeDefaults();

  if (g_failures != 0) {
    std::cerr << g_failures << " check(s) failed\n";
    return EXIT_FAILURE;
  }
  std::cout << "All surface_backend_test checks passed.\n";
  return EXIT_SUCCESS;
}
