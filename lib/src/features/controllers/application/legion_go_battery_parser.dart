// Parser for Lenovo Legion Go detachable controller battery reports.
//
// Validated on a Legion Go 83E1 (Bazzite 45, kernel 7.3.9, `hid-lenovo-go`)
// on USB interface 2 (`input2`, report ID `0x04`, 64 bytes passive stream at
// ~125 Hz; PID switches between `17ef:61eb` / `hidraw1` and `17ef:61ed` /
// `hidraw2`):
//
// - byte[0]  = 0x04 (report ID)
// - byte[5]  = left controller battery percent (0..100)
// - byte[6]  = left controller status (0x01 = on battery, 0x04 = charging/docked)
// - byte[7]  = right controller battery percent (0..100)
// - byte[8]  = right controller status (0x01 = on battery, 0x04 = charging/docked)
// - byte[12] = left controller link (0x03 = wireless, 0x02 = docked)
// - byte[13] = right controller link (0x03 = wireless, 0x02 = docked)

import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';

/// Minimum length of a Legion Go `0x04` input report carrying both batteries.
const legionGoBatteryReportMinLength = 14;

/// Report ID of the passive status report on USB interface 2 (`input2`).
const legionGoBatteryReportId = 0x04;

/// Status byte value observed when a controller is docked and charging.
const legionGoBatteryStatusCharging = 0x04;

/// Link byte value observed when a controller is attached to the console rails.
const legionGoBatteryLinkDocked = 0x02;

/// Name used for the left detachable controller.
const legionGoLeftControllerName = 'Legion Go Controller Left';

/// Name used for the right detachable controller.
const legionGoRightControllerName = 'Legion Go Controller Right';

/// Default path where the optional root helper writes the latest reading when
/// InputPlumber masks `/dev/hidraw*` with mode `000`.
const legionGoBatteryStatusFile = '/run/switch-launcher/legion-go-battery';

/// Parses a single `0x04` HID report into left/right [ControllerBattery]
/// entries. Returns an empty list if the frame is not a valid status report.
List<ControllerBattery> parseLegionGoBatteryReport(List<int> report) {
  if (report.length < legionGoBatteryReportMinLength) return const [];
  if (report[0] != legionGoBatteryReportId) return const [];

  final batteries = <ControllerBattery>[];
  final left = _parseSide(
    name: legionGoLeftControllerName,
    side: ControllerSide.left,
    percent: report[5],
    status: report[6],
    link: report[12],
  );
  if (left != null) batteries.add(left);

  final right = _parseSide(
    name: legionGoRightControllerName,
    side: ControllerSide.right,
    percent: report[7],
    status: report[8],
    link: report[13],
  );
  if (right != null) batteries.add(right);

  return batteries;
}

/// Parses the compact status file written by `switch-launcher-legion-battery`
/// (`native/daemon/src/legion_go_battery_main.cc`).
///
/// Format: key=value lines:
/// ```text
/// left_percent=98
/// left_status=4
/// right_percent=96
/// right_status=1
/// left_link=2
/// right_link=3
/// ```
///
/// Returns an empty list if the content has no valid side.
List<ControllerBattery> parseLegionGoBatteryFile(String content) {
  final values = <String, int>{};
  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim();
    final value = int.tryParse(line.substring(eq + 1).trim());
    if (value != null) values[key] = value;
  }

  final batteries = <ControllerBattery>[];
  final leftPercent = values['left_percent'];
  final leftStatus = values['left_status'];
  if (leftPercent != null && leftStatus != null) {
    final left = _parseSide(
      name: legionGoLeftControllerName,
      side: ControllerSide.left,
      percent: leftPercent,
      status: leftStatus,
      link: values['left_link'],
    );
    if (left != null) batteries.add(left);
  }

  final rightPercent = values['right_percent'];
  final rightStatus = values['right_status'];
  if (rightPercent != null && rightStatus != null) {
    final right = _parseSide(
      name: legionGoRightControllerName,
      side: ControllerSide.right,
      percent: rightPercent,
      status: rightStatus,
      link: values['right_link'],
    );
    if (right != null) batteries.add(right);
  }

  return batteries;
}

ControllerBattery? _parseSide({
  required String name,
  required ControllerSide side,
  required int percent,
  required int status,
  int? link,
}) {
  if (percent < 0 || percent > 100) return null;
  // A disconnected handle reports 0% with status 0.
  if (percent == 0 && status == 0) return null;
  final charging = status == legionGoBatteryStatusCharging;
  return ControllerBattery(
    name: name,
    percent: percent,
    charging: charging,
    docked: link == null ? charging : link == legionGoBatteryLinkDocked,
    side: side,
  );
}
