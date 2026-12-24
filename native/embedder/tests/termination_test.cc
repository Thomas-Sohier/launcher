#include "termination.h"
#include "wayland_connection.h"

#include <sys/socket.h>
#include <unistd.h>
#include <wayland-client.h>

#include <cstdint>
#include <cstdlib>
#include <functional>
#include <iostream>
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

struct FakeProcess {
  int asked = 0;
  int forced = 0;
  std::vector<std::pair<uint64_t, std::function<void()>>> timers;

  Termination::Hooks hooks() {
    return {
        .ask_app = [this] { ++asked; },
        .force_exit = [this] { ++forced; },
        .after =
            [this](uint64_t delay, std::function<void()> task) {
              timers.emplace_back(delay, std::move(task));
            },
    };
  }
};

void testClosingTheWindowAsksTheAppOnce() {
  FakeProcess process;
  Termination termination(process.hooks());
  CHECK(!termination.reason());

  termination.stop(StopReason::kWindowClosed);
  termination.stop(StopReason::kWindowClosed);

  CHECK(termination.reason() == StopReason::kWindowClosed);
  CHECK(process.asked == 1);
  CHECK(process.timers.size() == 1);
  CHECK(process.timers[0].first == Termination::kGraceNs);
  CHECK(process.forced == 0);
}

void testAnAppThatDoesNotExitIsForcedOut() {
  FakeProcess process;
  Termination termination(process.hooks());
  termination.stop(StopReason::kWindowClosed);
  process.timers[0].second();
  CHECK(process.forced == 1);
}

void testTheAppIsAskedOnceWhateverComesNext() {
  FakeProcess process;
  Termination termination(process.hooks());
  termination.stop(StopReason::kWindowClosed);
  termination.stop(StopReason::kDisplayLost);
  CHECK(termination.reason() == StopReason::kWindowClosed);
  CHECK(process.asked == 1);
  CHECK(process.timers.size() == 1);
}

// A socket pair stands for the compositor: no server is involved. Never built
// on Windows, where Unix sockets are banned from the tests.
void testALostCompositorIsReportedOnceAndNoLongerRead() {
  int fds[2] = {-1, -1};
  CHECK(socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, fds) == 0);
  wl_display* display = wl_display_connect_to_fd(fds[0]);
  CHECK(display != nullptr);
  if (display == nullptr) {
    return;
  }

  int lost = 0;
  WaylandConnection connection;
  connection.attach(display);
  connection.setLostHandler([&lost] { ++lost; });

  connection.prepare();
  CHECK(connection.state() == WaylandConnection::State::kReading);
  connection.dispatch(false);
  CHECK(connection.state() == WaylandConnection::State::kIdle);
  CHECK(lost == 0);

  close(fds[1]);
  connection.prepare();
  connection.dispatch(true);
  CHECK(connection.state() == WaylandConnection::State::kLost);
  CHECK(lost == 1);

  connection.prepare();
  connection.dispatch(true);
  CHECK(lost == 1);

  wl_display_disconnect(display);
}

}  // namespace

int main() {
  testClosingTheWindowAsksTheAppOnce();
  testAnAppThatDoesNotExitIsForcedOut();
  testTheAppIsAskedOnceWhateverComesNext();
  testALostCompositorIsReportedOnceAndNoLongerRead();

  if (g_failures != 0) {
    std::cerr << g_failures << " check(s) failed\n";
    return EXIT_FAILURE;
  }
  std::cout << "All termination_test checks passed.\n";
  return EXIT_SUCCESS;
}
