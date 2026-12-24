#include "legion_go_battery.h"

#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>

#include <fcntl.h>
#include <unistd.h>

namespace {

using namespace switch_launcher::daemon;

void check(bool condition, const char* expr, int line) {
  if (!condition) {
    std::cerr << "FAIL at line " << line << ": " << expr << '\n';
    std::exit(1);
  }
}

#define CHECK(expr) check((expr), #expr, __LINE__)

void writeFile(const std::filesystem::path& path, const std::string& content) {
  std::filesystem::create_directories(path.parent_path());
  std::ofstream out(path);
  CHECK(out.is_open());
  out << content;
}

std::string readFile(const std::filesystem::path& path) {
  std::ifstream in(path);
  CHECK(in.is_open());
  std::ostringstream ss;
  ss << in.rdbuf();
  return ss.str();
}

void testParseDetachedAndDockedReports() {
  // Real capture: 17ef:61eb, both detached (97% / 98% on battery)
  const uint8_t detached[] = {
      0x04, 0x3c, 0x74, 0x01, 0x00, 0x61, 0x01,
      0x62, 0x01, 0x01, 0x01, 0x01, 0x03, 0x03,
  };
  const auto s1 =
      parseLegionGoBatteryReport(detached, sizeof(detached));
  CHECK(s1.has_value());
  CHECK(s1->left_percent == 97);
  CHECK(s1->left_status == 1);
  CHECK(s1->right_percent == 98);
  CHECK(s1->right_status == 1);
  CHECK(s1->left_link == 3);
  CHECK(s1->right_link == 3);

  // Real capture: 17ef:61ed, left docked (98% charging / 96% on battery)
  const uint8_t docked[] = {
      0x04, 0x3c, 0x74, 0x01, 0x00, 0x62, 0x04,
      0x60, 0x01, 0x01, 0x01, 0x01, 0x02, 0x03,
  };
  const auto s2 =
      parseLegionGoBatteryReport(docked, sizeof(docked));
  CHECK(s2.has_value());
  CHECK(s2->left_percent == 98);
  CHECK(s2->left_status == 4);
  CHECK(s2->right_percent == 96);
  CHECK(s2->right_status == 1);
  CHECK(s2->left_link == 2);
  CHECK(s2->right_link == 3);

  // Invalid cases
  CHECK(!parseLegionGoBatteryReport(nullptr, 0).has_value());
  CHECK(!parseLegionGoBatteryReport(detached, 4).has_value());
  uint8_t wrong_id[14] = {};
  wrong_id[0] = 0x05;
  wrong_id[5] = 50;
  CHECK(!parseLegionGoBatteryReport(wrong_id, sizeof(wrong_id))
             .has_value());
  uint8_t both_off[14] = {};
  both_off[0] = 0x04;
  CHECK(!parseLegionGoBatteryReport(both_off, sizeof(both_off))
             .has_value());
}

void testFindHidrawAndWriteStatus() {
  namespace fs = std::filesystem;
  const fs::path root =
      fs::temp_directory_path() / "switch_launcher_legion_battery_test";
  std::error_code ec;
  fs::remove_all(root, ec);

  writeFile(root / "sys/class/hidraw/hidraw1/device/uevent",
            "DRIVER=hid-lenovo-go\n"
            "HID_ID=0003:000017EF:000061ED\n"
            "HID_PHYS=usb-0000:c2:00.3-3/input1\n");
  writeFile(root / "sys/class/hidraw/hidraw2/device/uevent",
            "DRIVER=hid-lenovo-go\n"
            "HID_ID=0003:000017EF:000061ED\n"
            "HID_PHYS=usb-0000:c2:00.3-3/input2\n");

  const auto found = findLegionGoHidraw(root.string());
  CHECK(found.has_value());
  CHECK(*found == (root / "dev/hidraw2").string());

  const fs::path status_file = root / "run/switch-launcher/legion-go-battery";
  LegionGoBatteryState state{
      .left_percent = 98,
      .left_status = 4,
      .right_percent = 96,
      .right_status = 1,
      .left_link = 2,
      .right_link = 3,
  };
  const std::string formatted =
      formatLegionGoBatteryStatus(state);
  CHECK(writeLegionGoBatteryStatus(status_file.string(),
                                                  formatted));
  CHECK(readFile(status_file) == formatted);

  fs::remove_all(root, ec);
}

// Reads from a pipe holding [bytes], with the writer still open or not.
std::optional<LegionGoBatteryState> readFromPipe(
    const uint8_t* bytes, size_t size, bool hang_up,
    std::chrono::milliseconds timeout) {
  int fds[2];
  CHECK(pipe2(fds, O_NONBLOCK | O_CLOEXEC) == 0);
  if (size > 0) CHECK(write(fds[1], bytes, size) == static_cast<ssize_t>(size));
  if (hang_up) close(fds[1]);
  const auto report = readLegionGoBatteryReport(fds[0], timeout);
  if (!hang_up) close(fds[1]);
  close(fds[0]);
  return report;
}

void testReadReport() {
  using namespace std::chrono_literals;
  const uint8_t report[] = {
      0x04, 0x3c, 0x74, 0x01, 0x00, 0x61, 0x01,
      0x62, 0x01, 0x01, 0x01, 0x01, 0x03, 0x03,
  };
  CHECK(readFromPipe(report, sizeof(report), false, 5s).has_value());
  CHECK(readFromPipe(report, sizeof(report), true, 5s).has_value());
  CHECK(!readFromPipe(nullptr, 0, false, 20ms).has_value());

  // An unplugged device returns at once instead of spinning until the timeout.
  const auto start = std::chrono::steady_clock::now();
  CHECK(!readFromPipe(nullptr, 0, true, 5s).has_value());
  CHECK(!readFromPipe(report, 4, true, 5s).has_value());
  CHECK(std::chrono::steady_clock::now() - start < 1s);
}

}  // namespace

int main() {
  testReadReport();
  testParseDetachedAndDockedReports();
  testFindHidrawAndWriteStatus();
  std::cout << "legion_go_battery_test passed\n";
  return 0;
}
