// Minimal root helper that reads Lenovo Legion Go detachable controller
// batteries from `/dev/hidraw*` (`hid-lenovo-go`, `input2`, report `0x04`) and
// writes `/run/switch-launcher/legion-go-battery` (mode 0644).
//
// Needed on Bazzite when InputPlumber hides `/dev/hidraw*` with mode 000 so the
// non-root launcher can still read both controller batteries safely.

#include "legion_go_battery.h"

#include <csignal>
#include <cstdlib>
#include <fcntl.h>
#include <poll.h>
#include <unistd.h>

#include <chrono>
#include <cstdint>
#include <cstdio>
#include <optional>
#include <string>

namespace {

constexpr int kReadIntervalSeconds = 5;
constexpr int kHeartbeatSeconds = 30;
constexpr int kReadTimeoutMs = 2000;
constexpr const char* kDefaultStatusPath =
    "/run/switch-launcher/legion-go-battery";

volatile std::sig_atomic_t g_running = 1;

void HandleSignal(int) { g_running = 0; }

void SleepInterruptible(int seconds) {
  for (int i = 0; i < seconds * 10 && g_running; ++i) {
    ::usleep(100 * 1000);
  }
}

std::optional<switch_daemon::LegionGoBatteryState> ReadOneReport(
    const std::string& device) {
  const int fd = ::open(device.c_str(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
  if (fd < 0) return std::nullopt;

  const auto deadline = std::chrono::steady_clock::now() +
                        std::chrono::milliseconds(kReadTimeoutMs);
  uint8_t buffer[64];

  while (g_running) {
    const auto now = std::chrono::steady_clock::now();
    if (now >= deadline) break;
    const int remaining_ms = static_cast<int>(
        std::chrono::duration_cast<std::chrono::milliseconds>(deadline - now)
            .count());
    pollfd pfd{};
    pfd.fd = fd;
    pfd.events = POLLIN;
    const int ready = ::poll(&pfd, 1, remaining_ms > 0 ? remaining_ms : 1);
    if (ready <= 0) continue;

    const ssize_t n = ::read(fd, buffer, sizeof(buffer));
    if (n <= 0) continue;
    if (auto parsed = switch_daemon::ParseLegionGoBatteryReport(
            buffer, static_cast<size_t>(n))) {
      ::close(fd);
      return parsed;
    }
  }

  ::close(fd);
  return std::nullopt;
}

}  // namespace

int main() {
  std::signal(SIGTERM, HandleSignal);
  std::signal(SIGINT, HandleSignal);

  const char* env_path = std::getenv("SWITCH_LAUNCHER_LEGION_BATTERY_FILE");
  const std::string status_path =
      (env_path != nullptr && env_path[0] != '\0') ? env_path
                                                   : kDefaultStatusPath;

  std::optional<std::string> last_content;
  auto last_write = std::chrono::steady_clock::time_point::min();

  while (g_running) {
    const auto device = switch_daemon::FindLegionGoHidraw();
    if (!device) {
      if (last_content) {
        ::unlink(status_path.c_str());
        last_content.reset();
      }
      SleepInterruptible(kReadIntervalSeconds);
      continue;
    }

    const auto state = ReadOneReport(*device);
    if (!state) {
      SleepInterruptible(kReadIntervalSeconds);
      continue;
    }

    const std::string content =
        switch_daemon::FormatLegionGoBatteryStatus(*state);
    const auto now = std::chrono::steady_clock::now();
    const bool heartbeat_due =
        last_write == std::chrono::steady_clock::time_point::min() ||
        std::chrono::duration_cast<std::chrono::seconds>(now - last_write)
                .count() >= kHeartbeatSeconds;

    if (!last_content || *last_content != content || heartbeat_due) {
      if (switch_daemon::WriteLegionGoBatteryStatus(status_path, content)) {
        last_content = content;
        last_write = now;
      } else {
        std::fprintf(stderr,
                     "switch-launcher-legion-battery: failed to write %s\n",
                     status_path.c_str());
      }
    }

    SleepInterruptible(kReadIntervalSeconds);
  }

  ::unlink(status_path.c_str());
  return 0;
}
