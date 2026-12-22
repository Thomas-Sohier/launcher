#include "hybrid_gamescope_backend.h"
#include "surface_backend.h"
#include "wayland_backend.h"
#include "x11_egl_backend.h"

#include <cstdlib>
#include <iostream>
#include <memory>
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

struct CallLog {
  std::vector<std::string> events;
};

class MockSurfaceBackend final : public SurfaceBackend {
 public:
  MockSurfaceBackend(std::string name, CallLog* log, std::vector<int> fds)
      : name_(std::move(name)), log_(log), fds_(std::move(fds)) {}

  bool init_result = true;
  bool create_result = true;
  bool make_current_result = true;
  bool present_result = true;
  bool above_only = false;
  SurfaceSize mock_size{1920, 1080, 1.0};

  bool initialize() override {
    log_->events.push_back(name_ + ":initialize");
    return init_result;
  }

  bool createView(ViewId id, SurfaceRole role) override {
    log_->events.push_back(name_ + ":createView:" + std::to_string(id) + ":" +
                           (role == SurfaceRole::kMain ? "main" : "guide"));
    return create_result;
  }

  bool makeCurrent(ViewId id) override {
    log_->events.push_back(name_ + ":makeCurrent:" + std::to_string(id));
    return make_current_result;
  }

  bool makeResourceCurrent() override {
    log_->events.push_back(name_ + ":makeResourceCurrent");
    return true;
  }

  bool clearCurrent() override {
    log_->events.push_back(name_ + ":clearCurrent");
    return true;
  }

  bool present(ViewId id) override {
    log_->events.push_back(name_ + ":present:" + std::to_string(id));
    return present_result;
  }

  void setVisible(ViewId id, SurfaceMode mode) override {
    const char* m = mode == SurfaceMode::kHidden
                        ? "hidden"
                        : (mode == SurfaceMode::kNotice ? "notice"
                                                        : "interactive");
    log_->events.push_back(name_ + ":setVisible:" + std::to_string(id) + ":" +
                           m);
  }

  SurfaceSize size(ViewId id) const override {
    (void)id;
    return mock_size;
  }

  bool aboveApplicationsOnly() const override { return above_only; }

  std::vector<int> pollFds() const override { return fds_; }

  void dispatchEvents() override {
    log_->events.push_back(name_ + ":dispatchEvents");
  }

  void* resolveGlProc(const char* proc_name) const override {
    if (proc_name == nullptr) {
      return nullptr;
    }
    return const_cast<MockSurfaceBackend*>(this);
  }

 private:
  std::string name_;
  CallLog* log_;
  std::vector<int> fds_;
};

void testTrackerMainView() {
  SurfaceViewTracker tracker(false);
  CHECK(!tracker.aboveApplicationsOnly());
  CHECK(tracker.registerView(kMainViewId, SurfaceRole::kMain,
                             SurfaceSize{1280, 720, 1.0}));
  // Duplicate ID must be rejected.
  CHECK(!tracker.registerView(kMainViewId, SurfaceRole::kMain));

  CHECK(tracker.hasView(kMainViewId));
  CHECK(tracker.isVisible(kMainViewId));
  CHECK(tracker.isInteractive(kMainViewId));
  CHECK(!tracker.isNotice(kMainViewId));
  // Not configured yet => not mapped, should not present.
  CHECK(!tracker.isMapped(kMainViewId));
  CHECK(!tracker.shouldPresent(kMainViewId));

  CHECK(tracker.setConfigured(kMainViewId, SurfaceSize{2560, 1600, 2.0}));
  CHECK(tracker.isConfigured(kMainViewId));
  CHECK(tracker.isMapped(kMainViewId));
  CHECK(tracker.shouldPresent(kMainViewId));
  CHECK(tracker.size(kMainViewId) == (SurfaceSize{2560, 1600, 2.0}));
  CHECK(tracker.size(kMainViewId).physicalWidth() == 5120);
  CHECK(tracker.size(kMainViewId).physicalHeight() == 3200);

  // Hiding stops presenting and unmaps immediately.
  CHECK(tracker.setMode(kMainViewId, SurfaceMode::kHidden));
  CHECK(!tracker.isVisible(kMainViewId));
  CHECK(!tracker.isMapped(kMainViewId));
  CHECK(!tracker.shouldPresent(kMainViewId));

  // Idempotent mode change returns false.
  CHECK(!tracker.setMode(kMainViewId, SurfaceMode::kHidden));
}

void testTrackerGuideViewLifecycle() {
  SurfaceViewTracker tracker(true);
  CHECK(tracker.aboveApplicationsOnly());
  tracker.setAboveApplicationsOnly(false);
  CHECK(!tracker.aboveApplicationsOnly());
  tracker.setAboveApplicationsOnly(true);
  CHECK(tracker.aboveApplicationsOnly());

  CHECK(tracker.registerView(kGuideViewId, SurfaceRole::kGuide,
                             SurfaceSize{2560, 1600, 1.0}));
  // Guide always starts hidden.
  CHECK(tracker.mode(kGuideViewId) == SurfaceMode::kHidden);
  CHECK(!tracker.isVisible(kGuideViewId));
  CHECK(!tracker.shouldPresent(kGuideViewId));
  CHECK(!tracker.isMapped(kGuideViewId));

  // Configure while hidden: still unmapped and zero frames allowed.
  CHECK(tracker.setConfigured(kGuideViewId, SurfaceSize{2560, 1600, 1.0}));
  CHECK(tracker.isConfigured(kGuideViewId));
  CHECK(!tracker.isMapped(kGuideViewId));
  CHECK(!tracker.shouldPresent(kGuideViewId));

  // Show interactive before first frame: presenting is allowed so Flutter can
  // draw the first frame, but mapped stays false until markFirstFrame().
  CHECK(tracker.setMode(kGuideViewId, SurfaceMode::kInteractive));
  CHECK(tracker.isVisible(kGuideViewId));
  CHECK(tracker.isInteractive(kGuideViewId));
  CHECK(!tracker.isNotice(kGuideViewId));
  CHECK(tracker.shouldPresent(kGuideViewId));
  CHECK(!tracker.isMapped(kGuideViewId));

  // First frame transitions Guide to mapped.
  CHECK(tracker.markFirstFrame(kGuideViewId));
  CHECK(tracker.isMapped(kGuideViewId));
  CHECK(!tracker.markFirstFrame(kGuideViewId));

  // Hide unmaps immediately and stops presenting.
  CHECK(tracker.setMode(kGuideViewId, SurfaceMode::kHidden));
  CHECK(!tracker.isMapped(kGuideViewId));
  CHECK(!tracker.shouldPresent(kGuideViewId));

  // Subsequent showNotice maps immediately because first frame already arrived.
  CHECK(tracker.setMode(kGuideViewId, SurfaceMode::kNotice));
  CHECK(tracker.isVisible(kGuideViewId));
  CHECK(tracker.isNotice(kGuideViewId));
  CHECK(!tracker.isInteractive(kGuideViewId));
  CHECK(tracker.isMapped(kGuideViewId));
  CHECK(tracker.shouldPresent(kGuideViewId));
}

void testTrackerResizeValidation() {
  SurfaceViewTracker tracker;
  CHECK(tracker.registerView(kMainViewId, SurfaceRole::kMain,
                             SurfaceSize{1280, 720, 1.5}));
  CHECK(tracker.setConfigured(kMainViewId));

  // Invalid dimensions are ignored.
  CHECK(!tracker.setSize(kMainViewId, SurfaceSize{0, 720, 1.5}));
  CHECK(!tracker.setSize(kMainViewId, SurfaceSize{1280, -1, 1.5}));
  CHECK(tracker.size(kMainViewId) == (SurfaceSize{1280, 720, 1.5}));

  // Zero pixel ratio preserves the existing valid ratio.
  CHECK(tracker.setSize(kMainViewId, SurfaceSize{1920, 1080, 0.0}));
  CHECK(tracker.size(kMainViewId) == (SurfaceSize{1920, 1080, 1.5}));

  // Valid pixel ratio update.
  CHECK(tracker.setPixelRatio(kMainViewId, 2.0));
  CHECK(!tracker.setPixelRatio(kMainViewId, 2.0));
  CHECK(!tracker.setPixelRatio(kMainViewId, 0.0));
  CHECK(tracker.size(kMainViewId).pixel_ratio == 2.0);
}

void testHybridBackendRoutingAndContextSwitch() {
  CallLog log;
  auto main_mock = std::make_unique<MockSurfaceBackend>("x11", &log,
                                                        std::vector<int>{10});
  auto guide_mock = std::make_unique<MockSurfaceBackend>("wl", &log,
                                                         std::vector<int>{20});
  auto* main_ptr = main_mock.get();
  auto* guide_ptr = guide_mock.get();
  main_ptr->mock_size = SurfaceSize{2560, 1600, 1.0};
  guide_ptr->mock_size = SurfaceSize{2560, 1600, 2.0};

  HybridGamescopeBackend hybrid(std::move(main_mock), std::move(guide_mock));
  CHECK(hybrid.aboveApplicationsOnly());
  CHECK(hybrid.initialize());
  CHECK(hybrid.createView(kMainViewId, SurfaceRole::kMain));
  CHECK(hybrid.createView(kGuideViewId, SurfaceRole::kGuide));
  // Mismatched id/role rejected.
  CHECK(!hybrid.createView(kMainViewId, SurfaceRole::kGuide));
  CHECK(!hybrid.createView(kGuideViewId, SurfaceRole::kMain));
  CHECK(!hybrid.createView(99, SurfaceRole::kGuide));

  const auto fds = hybrid.pollFds();
  CHECK(fds.size() == 2);
  CHECK(fds[0] == 10);
  CHECK(fds[1] == 20);

  CHECK(hybrid.size(kMainViewId) == (SurfaceSize{2560, 1600, 1.0}));
  CHECK(hybrid.size(kGuideViewId) == (SurfaceSize{2560, 1600, 2.0}));

  log.events.clear();
  CHECK(hybrid.makeCurrent(kMainViewId));
  CHECK(hybrid.resolveGlProc("glGetString") == main_ptr);
  CHECK(hybrid.makeCurrent(kGuideViewId));
  CHECK(hybrid.resolveGlProc("glGetString") == guide_ptr);
  CHECK(hybrid.makeResourceCurrent());
  CHECK(hybrid.clearCurrent());

  // Switching X11 -> Wayland must clear X11 before making Wayland current,
  // and switching back to resource context (X11) must clear Wayland first.
  const std::vector<std::string> expected = {
      "x11:makeCurrent:0",
      "x11:clearCurrent",
      "wl:makeCurrent:1",
      "wl:clearCurrent",
      "x11:makeResourceCurrent",
      "x11:clearCurrent",
  };
  CHECK(log.events == expected);

  log.events.clear();
  hybrid.setVisible(kGuideViewId, SurfaceMode::kNotice);
  CHECK(hybrid.present(kGuideViewId));
  hybrid.dispatchEvents();
  const std::vector<std::string> expected_ops = {
      "wl:setVisible:1:notice",
      "wl:present:1",
      "x11:dispatchEvents",
      "wl:dispatchEvents",
  };
  CHECK(log.events == expected_ops);
}

void testHybridBackendInitFailure() {
  CallLog log;
  auto main_mock = std::make_unique<MockSurfaceBackend>("x11", &log,
                                                        std::vector<int>{});
  auto guide_mock = std::make_unique<MockSurfaceBackend>("wl", &log,
                                                         std::vector<int>{});
  guide_mock->init_result = false;

  HybridGamescopeBackend hybrid(std::move(main_mock), std::move(guide_mock));
  CHECK(!hybrid.initialize());
  CHECK(hybrid.aboveApplicationsOnly());
}

void testConcreteBackendsLinkAndSafeDefaults() {
  WaylandBackend wl;
  CHECK(!wl.aboveApplicationsOnly());
  CHECK(wl.pollFds().empty());
  CHECK(!wl.makeCurrent(kMainViewId));
  CHECK(!wl.present(kMainViewId));
  CHECK(wl.clearCurrent());

  X11EglBackend x11;
  CHECK(!x11.aboveApplicationsOnly());
  CHECK(x11.pollFds().empty());
  CHECK(!x11.makeCurrent(kMainViewId));
  CHECK(!x11.present(kMainViewId));
  CHECK(x11.clearCurrent());

  HybridGamescopeBackend hybrid;
  CHECK(hybrid.aboveApplicationsOnly());
}

}  // namespace

int main() {
  testTrackerMainView();
  testTrackerGuideViewLifecycle();
  testTrackerResizeValidation();
  testHybridBackendRoutingAndContextSwitch();
  testHybridBackendInitFailure();
  testConcreteBackendsLinkAndSafeDefaults();

  if (g_failures != 0) {
    std::cerr << g_failures << " check(s) failed\n";
    return EXIT_FAILURE;
  }
  std::cout << "All surface_backend_test checks passed.\n";
  return EXIT_SUCCESS;
}
