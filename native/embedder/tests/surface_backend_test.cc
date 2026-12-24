#include "surface_backend.h"
#include "wayland_backend.h"
#include "x11_egl_backend.h"

#include <cstdlib>
#include <iostream>
#include <mutex>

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

ViewState shownView() {
  return {.mode = SurfaceMode::kInteractive,
          .handshake = Handshake::kConfigured,
          .size = {1280, 720, 1.0}};
}

void testNothingIsPresentedBeforeConfigure() {
  ViewState view{.mode = SurfaceMode::kInteractive, .size = {1280, 720, 1.0}};
  CHECK(view.awaitsConfigure());
  CHECK(!view.isPresentable());

  CHECK(view.configure());
  CHECK(view.handshake == Handshake::kConfigured);
  CHECK(view.isPresentable());

  view.presented();
  CHECK(view.handshake == Handshake::kMapped);
  CHECK(view.isPresentable());
  // A later configure (resize) is acknowledged and changes nothing.
  CHECK(view.configure());
  CHECK(view.handshake == Handshake::kMapped);
}

void testHiddenViewIsNeverPresented() {
  ViewState view{.size = {1280, 720, 1.0}};
  CHECK(!view.isVisible());
  CHECK(view.configure());
  CHECK(!view.isPresentable());

  view.mode = SurfaceMode::kNotice;
  CHECK(view.isPresentable());
  view.presented();
  CHECK(view.hide());
  CHECK(!view.isPresentable());
}

void testHidingUnmappedSurfaceKeepsItsConfigure() {
  ViewState view = shownView();
  // No buffer yet: nothing to detach, no new configure will come.
  CHECK(!view.hide());
  CHECK(view.handshake == Handshake::kConfigured);
  view.mode = SurfaceMode::kInteractive;
  CHECK(view.isPresentable());
}

void testConfigureSentBeforeUnmapIsStale() {
  ViewState view = shownView();
  view.presented();
  CHECK(view.hide());
  CHECK(view.handshake == Handshake::kUnmapping);
  CHECK(!view.configure());

  // Shown again before the server answered: still nothing to present.
  view.mode = SurfaceMode::kInteractive;
  CHECK(view.awaitsConfigure());
  CHECK(!view.isPresentable());
  CHECK(!view.configure());

  view.unmapAcknowledged();
  CHECK(view.handshake == Handshake::kUnconfigured);
  CHECK(!view.isPresentable());
  CHECK(view.configure());
  CHECK(view.isPresentable());

  // A late acknowledgment does not undo a configure.
  view.unmapAcknowledged();
  CHECK(view.handshake == Handshake::kConfigured);
}

void testClosedSurfaceStaysClosed() {
  ViewState view = shownView();
  view.close();
  CHECK(!view.isVisible());
  CHECK(!view.configure());
  view.mode = SurfaceMode::kInteractive;
  CHECK(!view.awaitsConfigure());
  CHECK(!view.isPresentable());
}

void testResizeValidation() {
  ViewState view = shownView();
  view.size = {1280, 720, 1.5};

  // Invalid dimensions are ignored.
  CHECK(!view.resize({0, 720, 1.5}));
  CHECK(!view.resize({1280, -1, 1.5}));
  CHECK(view.size == (SurfaceSize{1280, 720, 1.5}));

  // Zero pixel ratio preserves the existing valid ratio.
  CHECK(view.resize({1920, 1080, 0.0}));
  CHECK(view.size == (SurfaceSize{1920, 1080, 1.5}));

  CHECK(view.resize({1920, 1080, 2.0}));
  CHECK(!view.resize({1920, 1080, 2.0}));
  CHECK(view.size.physicalWidth() == 3840);
  CHECK(view.size.physicalHeight() == 2160);
}

void testStoreHoldsOneStatePerView() {
  ViewStore<int> store;
  CHECK(!store.state(kMainViewId));
  {
    const std::lock_guard<std::mutex> lock(store.mutex);
    CHECK(store.find(kMainViewId) == nullptr);
    store.views.emplace(kMainViewId,
                        ViewStore<int>::View{.state = shownView(), .surface = 7});
    CHECK(store.find(kMainViewId)->surface == 7);
  }
  CHECK(store.state(kMainViewId)->isPresentable());
  CHECK(!store.state(kGuideViewId));
}

void testConcreteBackendsLinkAndSafeDefaults() {
  WaylandBackend wl;
  CHECK(wl.pollFds().empty());
  CHECK(!wl.view(kMainViewId));
  CHECK(!wl.makeCurrent());
  CHECK(!wl.presentFrame(kMainViewId, {}));
  CHECK(wl.clearCurrent());

  X11EglBackend x11;
  CHECK(x11.pollFds().empty());
  CHECK(!x11.view(kMainViewId));
  CHECK(!x11.makeCurrent());
  CHECK(!x11.presentFrame(kMainViewId, {}));
  CHECK(x11.clearCurrent());
}

}  // namespace

int main() {
  testNothingIsPresentedBeforeConfigure();
  testHiddenViewIsNeverPresented();
  testHidingUnmappedSurfaceKeepsItsConfigure();
  testConfigureSentBeforeUnmapIsStale();
  testClosedSurfaceStaysClosed();
  testResizeValidation();
  testStoreHoldsOneStatePerView();
  testConcreteBackendsLinkAndSafeDefaults();

  if (g_failures != 0) {
    std::cerr << g_failures << " check(s) failed\n";
    return EXIT_FAILURE;
  }
  std::cout << "All surface_backend_test checks passed.\n";
  return EXIT_SUCCESS;
}
