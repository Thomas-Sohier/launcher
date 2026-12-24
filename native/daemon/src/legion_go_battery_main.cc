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
#include <unistd.h>

#include <chrono>
#include <cstdint>
#include <cstdio>
#include <optional>
#include <string>

namespace {

using namespace switch_launcher::daemon;

constexpr int kReadIntervalSeconds = 5;
constexpr int kHeartbeatSeconds = 30;
constexpr int kReadTimeoutMs = 2000;
constexpr const char* kDefaultStatusPath =
    "/run/switch-launcher/legion-go-battery";

volatile std::sig_atomic_t g_running = 1;

void handleSignal(int) { g_running = 0; }

void sleepInterruptible(int seconds) {
  for (int i = 0; i < seconds * 10 && g_running; ++i) {
    ::usleep(100 * 1000);
  }
}

std::optional<LegionGoBatteryState> readOneReport(const std::string& device) {
  const int fd = ::open(device.c_str(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
  if (fd < 0) return std::nullopt;
  const auto report = readLegionGoBatteryReport(
      fd, std::chrono::milliseconds(kReadTimeoutMs));
  ::close(fd);
  return report;
}

}  // namespace

int main() {
  std::signal(SIGTERM, handleSignal);
  std::signal(SIGINT, handleSignal);

  const char* env_path = std::getenv("SWITCH_LAUNCHER_LEGION_BATTERY_FILE");
  const std::string status_path =
      (env_path != nullptr && env_path[0] != '\0') ? env_path
                                                   : kDefaultStatusPath;

  std::optional<std::string> last_content;
  auto last_write = std::chrono::steady_clock::time_point::min();

  while (g_running) {
    const auto device = findLegionGoHidraw();
    if (!device) {
      if (last_content) {
        ::unlink(status_path.c_str());
        last_content.reset();
      }
      sleepInterruptible(kReadIntervalSeconds);
      continue;
    }

    const auto state = readOneReport(*device);
    if (!state) {
      sleepInterruptible(kReadIntervalSeconds);
      continue;
    }

    const std::string content =
        formatLegionGoBatteryStatus(*state);
    const auto now = std::chrono::steady_clock::now();
    const bool heartbeat_due =
        last_write == std::chrono::steady_clock::time_point::min() ||
        std::chrono::duration_cast<std::chrono::seconds>(now - last_write)
                .count() >= kHeartbeatSeconds;

    if (!last_content || *last_content != content || heartbeat_due) {
      if (writeLegionGoBatteryStatus(status_path, content)) {
        last_content = content;
        last_write = now;
      } else {
        std::fprintf(stderr,
                     "switch-launcher-legion-battery: failed to write %s\n",
                     status_path.c_str());
      }
    }

    sleepInterruptible(kReadIntervalSeconds);
  }

  ::unlink(status_path.c_str());
  return 0;
}
