// The icon of the machine's battery, the same wherever it is shown.

import 'package:flutter/widgets.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_ui/launcher_ui.dart';

IconData batteryIcon(BatteryStatus status) =>
    status.charge == BatteryCharge.full
    ? LucideIcons.batteryFull
    : switch (status.percent) {
        > 80 => LucideIcons.batteryFull,
        > 35 => LucideIcons.batteryMedium,
        > 10 => LucideIcons.batteryLow,
        _ => LucideIcons.battery,
      };
