#include "legion_go_battery.h"

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace switch_daemon {
namespace {

constexpr uint8_t kReportIdStatus = 0x04;
constexpr size_t kMinReportSize = 14;

std::string ReadTextFile(const std::filesystem::path& path) {
  std::ifstream in(path);
  if (!in.is_open()) return {};
  std::ostringstream ss;
  ss << in.rdbuf();
  return ss.str();
}

}  // namespace

std::optional<std::string> FindLegionGoHidraw(const std::string& root) {
  namespace fs = std::filesystem;
  const fs::path hidraw_dir = fs::path(root) / "sys" / "class" / "hidraw";
  std::error_code ec;
  if (!fs::exists(hidraw_dir, ec) || ec) return std::nullopt;

  std::vector<fs::path> entries;
  for (const auto& entry : fs::directory_iterator(hidraw_dir, ec)) {
    if (ec) return std::nullopt;
    entries.push_back(entry.path());
  }
  std::sort(entries.begin(), entries.end());

  for (const auto& entry : entries) {
    const std::string uevent = ReadTextFile(entry / "device" / "uevent");
    if (uevent.find("DRIVER=hid-lenovo-go") != std::string::npos &&
        uevent.find("input2") != std::string::npos) {
      return (fs::path(root) / "dev" / entry.filename()).string();
    }
  }
  return std::nullopt;
}

std::optional<LegionGoBatteryState> ParseLegionGoBatteryReport(
    const uint8_t* data, size_t size) {
  if (data == nullptr || size < kMinReportSize) return std::nullopt;
  if (data[0] != kReportIdStatus) return std::nullopt;

  LegionGoBatteryState state;
  state.left_percent = static_cast<int>(data[5]);
  state.left_status = static_cast<int>(data[6]);
  state.right_percent = static_cast<int>(data[7]);
  state.right_status = static_cast<int>(data[8]);
  state.left_link = static_cast<int>(data[12]);
  state.right_link = static_cast<int>(data[13]);

  if (state.left_percent > 100 || state.right_percent > 100) {
    return std::nullopt;
  }
  if (state.left_percent == 0 && state.left_status == 0 &&
      state.right_percent == 0 && state.right_status == 0) {
    return std::nullopt;
  }
  return state;
}

std::string FormatLegionGoBatteryStatus(const LegionGoBatteryState& state) {
  std::ostringstream ss;
  ss << "left_percent=" << state.left_percent << '\n'
     << "left_status=" << state.left_status << '\n'
     << "right_percent=" << state.right_percent << '\n'
     << "right_status=" << state.right_status << '\n'
     << "left_link=" << state.left_link << '\n'
     << "right_link=" << state.right_link << '\n';
  return ss.str();
}

bool WriteLegionGoBatteryStatus(const std::string& status_path,
                                const std::string& content) {
  namespace fs = std::filesystem;
  const fs::path path(status_path);
  const fs::path parent = path.parent_path();
  if (!parent.empty()) {
    std::error_code ec;
    fs::create_directories(parent, ec);
    if (ec) return false;
    ::chmod(parent.c_str(), 0755);
  }

  const std::string tmp_path = status_path + ".tmp";
  const int fd =
      ::open(tmp_path.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
  if (fd < 0) return false;

  size_t written = 0;
  while (written < content.size()) {
    const ssize_t n =
        ::write(fd, content.data() + written, content.size() - written);
    if (n <= 0) {
      ::close(fd);
      ::unlink(tmp_path.c_str());
      return false;
    }
    written += static_cast<size_t>(n);
  }

  if (::fchmod(fd, 0644) != 0 || ::close(fd) != 0) {
    ::unlink(tmp_path.c_str());
    return false;
  }
  if (::rename(tmp_path.c_str(), status_path.c_str()) != 0) {
    ::unlink(tmp_path.c_str());
    return false;
  }
  return true;
}

}  // namespace switch_daemon
