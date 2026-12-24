#pragma once

#include <chrono>
#include <cstdint>
#include <optional>
#include <string>
#include <vector>

namespace switch_launcher::daemon {

struct LegionGoBatteryState {
  int left_percent = 0;
  int left_status = 0;
  int right_percent = 0;
  int right_status = 0;
  int left_link = 0;
  int right_link = 0;

  bool operator==(const LegionGoBatteryState& other) const = default;
};

/// Finds `/dev/hidrawX` matching `DRIVER=hid-lenovo-go` and `input2` under
/// [root] (default `/`). Works across PID changes (`17ef:61eb` / `17ef:61ed`).
std::optional<std::string> findLegionGoHidraw(const std::string& root = "/");

/// Parses a single `0x04` HID report (>= 14 bytes) from `input2`.
///
/// Layout validated on Legion Go 83E1 (Bazzite 45, kernel 7.3.9):
/// - byte[0]  = 0x04 (report ID)
/// - byte[5]  = left percent (0..100)
/// - byte[6]  = left status (0x01 on battery, 0x04 charging/docked)
/// - byte[7]  = right percent (0..100)
/// - byte[8]  = right status (0x01 on battery, 0x04 charging/docked)
/// - byte[12] = left link (0x03 wireless, 0x02 docked)
/// - byte[13] = right link (0x03 wireless, 0x02 docked)
std::optional<LegionGoBatteryState> parseLegionGoBatteryReport(
    const uint8_t* data, size_t size);

/// Waits on the non-blocking [fd] for the next status report. Empty on timeout,
/// signal, hang-up or read error.
std::optional<LegionGoBatteryState> readLegionGoBatteryReport(
    int fd, std::chrono::milliseconds timeout);

/// Formats [state] as key=value lines consumed by `LinuxControllerBattery`.
std::string formatLegionGoBatteryStatus(const LegionGoBatteryState& state);

/// Atomically writes [content] to [status_path] with mode `0644` (creating its
/// parent directory with mode `0755` if missing).
bool writeLegionGoBatteryStatus(const std::string& status_path,
                                const std::string& content);

}  // namespace switch_launcher::daemon
