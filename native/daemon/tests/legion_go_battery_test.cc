#include "legion_go_battery.h"

#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>

namespace {

void Check(bool condition, const char* expr, int line) {
  if (!condition) {
    std::cerr << "FAIL at line " << line << ": " << expr << '\n';
    std::exit(1);
  }
}

#define CHECK(expr) Check((expr), #expr, __LINE__)

void WriteFile(const std::filesystem::path& path, const std::string& content) {
  std::filesystem::create_directories(path.parent_path());
  std::ofstream out(path);
  CHECK(out.is_open());
  out << content;
}

std::string ReadFile(const std::filesystem::path& path) {
  std::ifstream in(path);
  CHECK(in.is_open());
  std::ostringstream ss;
  ss << in.rdbuf();
  return ss.str();
}

void TestParseDetachedAndDockedReports() {
  // Real capture: 17ef:61eb, both detached (97% / 98% on battery)
  const uint8_t detached[] = {
      0x04, 0x3c, 0x74, 0x01, 0x00, 0x61, 0x01,
      0x62, 0x01, 0x01, 0x01, 0x01, 0x03, 0x03,
  };
  const auto s1 =
      switch_daemon::ParseLegionGoBatteryReport(detached, sizeof(detached));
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
      switch_daemon::ParseLegionGoBatteryReport(docked, sizeof(docked));
  CHECK(s2.has_value());
  CHECK(s2->left_percent == 98);
  CHECK(s2->left_status == 4);
  CHECK(s2->right_percent == 96);
  CHECK(s2->right_status == 1);
  CHECK(s2->left_link == 2);
  CHECK(s2->right_link == 3);

  // Invalid cases
  CHECK(!switch_daemon::ParseLegionGoBatteryReport(nullptr, 0).has_value());
  CHECK(!switch_daemon::ParseLegionGoBatteryReport(detached, 4).has_value());
  uint8_t wrong_id[14] = {};
  wrong_id[0] = 0x05;
  wrong_id[5] = 50;
  CHECK(!switch_daemon::ParseLegionGoBatteryReport(wrong_id, sizeof(wrong_id))
             .has_value());
  uint8_t both_off[14] = {};
  both_off[0] = 0x04;
  CHECK(!switch_daemon::ParseLegionGoBatteryReport(both_off, sizeof(both_off))
             .has_value());
}

void TestFindHidrawAndWriteStatus() {
  namespace fs = std::filesystem;
  const fs::path root =
      fs::temp_directory_path() / "switch_launcher_legion_battery_test";
  std::error_code ec;
  fs::remove_all(root, ec);

  WriteFile(root / "sys/class/hidraw/hidraw1/device/uevent",
            "DRIVER=hid-lenovo-go\n"
            "HID_ID=0003:000017EF:000061ED\n"
            "HID_PHYS=usb-0000:c2:00.3-3/input1\n");
  WriteFile(root / "sys/class/hidraw/hidraw2/device/uevent",
            "DRIVER=hid-lenovo-go\n"
            "HID_ID=0003:000017EF:000061ED\n"
            "HID_PHYS=usb-0000:c2:00.3-3/input2\n");

  const auto found = switch_daemon::FindLegionGoHidraw(root.string());
  CHECK(found.has_value());
  CHECK(*found == (root / "dev/hidraw2").string());

  const fs::path status_file = root / "run/switch-launcher/legion-go-battery";
  switch_daemon::LegionGoBatteryState state{
      .left_percent = 98,
      .left_status = 4,
      .right_percent = 96,
      .right_status = 1,
      .left_link = 2,
      .right_link = 3,
  };
  const std::string formatted =
      switch_daemon::FormatLegionGoBatteryStatus(state);
  CHECK(switch_daemon::WriteLegionGoBatteryStatus(status_file.string(),
                                                  formatted));
  CHECK(ReadFile(status_file) == formatted);

  fs::remove_all(root, ec);
}

}  // namespace

int main() {
  TestParseDetachedAndDockedReports();
  TestFindHidrawAndWriteStatus();
  std::cout << "legion_go_battery_test passed\n";
  return 0;
}
