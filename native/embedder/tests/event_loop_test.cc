#include "event_loop.h"
#include "engine_host.h"
#include "surface_backend.h"

#include <sys/epoll.h>
#include <unistd.h>

#include <atomic>
#include <chrono>
#include <cstdlib>
#include <iostream>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <variant>
#include <vector>

namespace {

using switch_launcher::embedder::EngineHost;
using switch_launcher::embedder::EngineHostConfig;
using switch_launcher::embedder::EventLoop;
using switch_launcher::embedder::SurfaceBackend;
using switch_launcher::embedder::SurfaceMode;
using switch_launcher::embedder::SurfaceRole;
using switch_launcher::embedder::Handshake;
using switch_launcher::embedder::SurfaceSize;
using switch_launcher::embedder::ViewState;
using switch_launcher::embedder::ViewStore;
using switch_launcher::embedder::ViewId;
using switch_launcher::embedder::kGuideViewId;
using switch_launcher::embedder::kMainViewId;

int g_failures = 0;

void check(bool condition, const char* expr, int line) {
  if (!condition) {
    std::cerr << "FAIL line " << line << ": " << expr << '\n';
    ++g_failures;
  }
}

#define CHECK(expr) check((expr), #expr, __LINE__)

void testIdleDoesNotWake() {
  EventLoop loop;
  CHECK(loop.isValid());
  CHECK(loop.isCurrentThread());

  const auto t0 = std::chrono::steady_clock::now();
  const int dispatched = loop.runOnce(25);
  const auto elapsed_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                              std::chrono::steady_clock::now() - t0)
                              .count();

  CHECK(dispatched == 0);
  CHECK(elapsed_ms >= 20);
}

void testCrossThreadWakeup() {
  EventLoop loop;
  CHECK(loop.isValid());

  std::atomic<bool> ran{false};
  std::atomic<bool> was_current_thread{false};

  std::thread worker([&]() {
    CHECK(!loop.isCurrentThread());
    std::this_thread::sleep_for(std::chrono::milliseconds(15));
    loop.postTask(0, [&]() {
      ran.store(true);
      was_current_thread.store(loop.isCurrentThread());
    });
  });

  const int dispatched = loop.runOnce(1000);
  worker.join();

  CHECK(dispatched == 1);
  CHECK(ran.load());
  CHECK(was_current_thread.load());
}

void testOrderedDelayedTasks() {
  EventLoop loop;
  CHECK(loop.isValid());

  std::vector<int> order;
  const uint64_t base = EventLoop::monotonicNowNs();
  constexpr uint64_t kMs = 1000000ULL;

  // Post out of order: 30ms, 10ms, 20ms, plus two tied at 10ms.
  loop.postTask(base + 30 * kMs, [&]() { order.push_back(3); });
  loop.postTask(base + 10 * kMs, [&]() { order.push_back(1); });
  loop.postTask(base + 20 * kMs, [&]() { order.push_back(2); });
  loop.postTask(base + 10 * kMs, [&]() { order.push_back(10); });

  const auto deadline =
      std::chrono::steady_clock::now() + std::chrono::milliseconds(500);
  while (order.size() < 4 && std::chrono::steady_clock::now() < deadline) {
    loop.runOnce(50);
  }

  const std::vector<int> expected = {1, 10, 2, 3};
  CHECK(order == expected);

  // After all tasks ran, timerfd must be disarmed (no spurious wakeups).
  CHECK(loop.runOnce(25) == 0);
}

void testAddRemovePipeFd() {
  EventLoop loop;
  CHECK(loop.isValid());

  int fds[2] = {-1, -1};
  CHECK(::pipe(fds) == 0);

  int reads = 0;
  std::string received;

  CHECK(loop.addFd(fds[0], EPOLLIN, [&](int fd, uint32_t events) {
    CHECK((events & EPOLLIN) != 0);
    char buf[16]{};
    const ssize_t n = ::read(fd, buf, sizeof(buf));
    if (n > 0) {
      received.append(buf, static_cast<size_t>(n));
    }
    ++reads;
  }));
  // Duplicate registration must be rejected.
  CHECK(!loop.addFd(fds[0], EPOLLIN, [](int, uint32_t) {}));

  const char msg[] = "ping";
  CHECK(::write(fds[1], msg, 4) == 4);

  CHECK(loop.runOnce(200) == 1);
  CHECK(reads == 1);
  CHECK(received == "ping");

  // Remove fd and verify no further callbacks fire.
  CHECK(loop.removeFd(fds[0]));
  CHECK(!loop.removeFd(fds[0]));
  CHECK(::write(fds[1], msg, 4) == 4);
  CHECK(loop.runOnce(20) == 0);
  CHECK(reads == 1);

  ::close(fds[0]);
  ::close(fds[1]);
}

void testSourcePreparesAndDispatchesAroundEveryWait() {
  EventLoop loop;
  int fds[2] = {-1, -1};
  CHECK(::pipe(fds) == 0);

  std::vector<std::string> calls;
  CHECK(loop.addSource(
      fds[0], [&] { calls.push_back("prepare"); },
      [&](bool readable) {
        calls.push_back(readable ? "read" : "cancel");
        char buf[16];
        if (readable) {
          CHECK(::read(fds[0], buf, sizeof(buf)) > 0);
        }
      }));

  // Nothing to read: what was prepared is still cancelled.
  CHECK(loop.runOnce(10) == 0);
  CHECK(calls == (std::vector<std::string>{"prepare", "cancel"}));

  // Woken by something else, the source goes first.
  calls.clear();
  loop.postTask(0, [&] { calls.push_back("task"); });
  loop.runOnce(200);
  CHECK(calls == (std::vector<std::string>{"prepare", "cancel", "task"}));

  calls.clear();
  CHECK(::write(fds[1], "x", 1) == 1);
  CHECK(loop.runOnce(200) == 1);
  CHECK(calls == (std::vector<std::string>{"prepare", "read"}));

  calls.clear();
  CHECK(loop.removeFd(fds[0]));
  loop.runOnce(10);
  CHECK(calls.empty());

  ::close(fds[0]);
  ::close(fds[1]);
}

void testStopFromAnotherThread() {
  EventLoop loop;
  CHECK(loop.isValid());

  const auto start = std::chrono::steady_clock::now();
  std::thread stopper([&]() {
    std::this_thread::sleep_for(std::chrono::milliseconds(20));
    loop.stop();
  });

  loop.run();
  stopper.join();

  const auto elapsed_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                              std::chrono::steady_clock::now() - start)
                              .count();
  CHECK(elapsed_ms >= 15);
  CHECK(elapsed_ms < 500);
}

class MockBackend final : public SurfaceBackend {
 public:
  int present_count_main = 0;
  int present_count_guide = 0;
  SurfaceMode guide_mode = SurfaceMode::kHidden;
  ViewStore<std::monostate> views;

  bool initialize() override { return true; }
  bool createView(ViewId id, SurfaceRole role) override {
    const std::lock_guard<std::mutex> lock(views.mutex);
    return views.views
        .emplace(id, ViewStore<std::monostate>::View{
                         .state = {.mode = role == SurfaceRole::kMain
                                               ? SurfaceMode::kInteractive
                                               : SurfaceMode::kHidden,
                                   .handshake = Handshake::kConfigured,
                                   .size = {1920, 1080, 1.0}}})
        .second;
  }
  std::optional<ViewState> view(ViewId id) const override {
    return views.state(id);
  }
  bool makeCurrent() override { return true; }
  bool makeResourceCurrent() override { return true; }
  bool clearCurrent() override { return true; }

  bool presentFrame(ViewId id, const std::function<void()>&) override {
    const auto state = views.state(id);
    if (state && state->isPresentable()) {
      if (id == kMainViewId) ++present_count_main;
      if (id == kGuideViewId) ++present_count_guide;
    }
    return true;
  }

  void setVisible(ViewId id, SurfaceMode mode) override {
    if (id == kGuideViewId) guide_mode = mode;
    const std::lock_guard<std::mutex> lock(views.mutex);
    if (auto* found = views.find(id)) found->state.mode = mode;
  }

  std::vector<int> pollFds() const override { return {}; }
  void dispatchEvents(bool) override {}
  void* resolveGlProc(const char*) const override { return nullptr; }
};

#if HAVE_FLUTTER_ENGINE
// A real engine needs a Dart project: without one, start() must fail cleanly.
void testEngineHostWithoutProjectFails() {
  EventLoop loop;
  MockBackend backend;
  EngineHost host(backend, loop);

  CHECK(!host.start(EngineHostConfig{}));
  CHECK(!host.isRunning());
}
#else
void testEngineHostStubVisibilityGating() {
  EventLoop loop;
  MockBackend backend;
  EngineHost host(backend, loop);

  CHECK(host.start(EngineHostConfig{}));
  CHECK(host.isRunning());
  CHECK(host.isViewVisible(kMainViewId));
  CHECK(!host.hasGuideView());
  CHECK(host.presentViewIfVisible(kMainViewId));
  CHECK(backend.present_count_main == 1);

  CHECK(host.createGuideView());
  CHECK(host.hasGuideView());
  CHECK(!host.isViewVisible(kGuideViewId));

  // Hidden Guide view must never trigger backend present().
  CHECK(host.presentViewIfVisible(kGuideViewId));
  CHECK(backend.present_count_guide == 0);

  host.setGuideVisible(SurfaceMode::kInteractive);
  CHECK(host.isViewVisible(kGuideViewId));
  CHECK(backend.guide_mode == SurfaceMode::kInteractive);
  CHECK(host.presentViewIfVisible(kGuideViewId));
  CHECK(backend.present_count_guide == 1);

  host.setGuideVisible(SurfaceMode::kHidden);
  CHECK(!host.isViewVisible(kGuideViewId));
  CHECK(host.presentViewIfVisible(kGuideViewId));
  CHECK(backend.present_count_guide == 1);

  // A surface the compositor closed is gone; showing the Guide again makes a
  // new one.
  {
    const std::lock_guard<std::mutex> lock(backend.views.mutex);
    backend.views.views.erase(kGuideViewId);
  }
  CHECK(host.hasGuideView());
  host.setGuideVisible(SurfaceMode::kHidden);
  CHECK(!backend.view(kGuideViewId));
  host.setGuideVisible(SurfaceMode::kInteractive);
  CHECK(host.isViewVisible(kGuideViewId));

  host.shutdown();
  CHECK(!host.isRunning());
}
#endif

}  // namespace

int main() {
  testIdleDoesNotWake();
  testCrossThreadWakeup();
  testOrderedDelayedTasks();
  testAddRemovePipeFd();
  testSourcePreparesAndDispatchesAroundEveryWait();
  testStopFromAnotherThread();
#if HAVE_FLUTTER_ENGINE
  testEngineHostWithoutProjectFails();
#else
  testEngineHostStubVisibilityGating();
#endif

  if (g_failures != 0) {
    std::cerr << g_failures << " check(s) failed\n";
    return EXIT_FAILURE;
  }
  std::cout << "All event_loop_test checks passed.\n";
  return EXIT_SUCCESS;
}
