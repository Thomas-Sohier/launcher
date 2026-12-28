// System power actions, Riverpod-wrapped.
//
// This is the *only* place that knows which platform backends exist, mirroring
// `inputServiceProvider`. Everything above depends on the `PowerPort`
// contract, so tests inject a fake and never suspend or shut down the machine
// running them.
//
// Adding a target later: write `<os>_power.dart` next to this feature
// implementing `PowerPort` (extend `CommandPower` when the platform is driven
// by one external command per action), add one branch below, add its argv test.
// No widget, model or shell change is required.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/features/power/application/linux_power.dart';
import 'package:switch_launcher/src/features/power/application/macos_power.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/application/sleep_timer.dart';
import 'package:switch_launcher/src/features/power/application/windows_power.dart';
import 'package:switch_launcher/src/features/power/models/sleep_timer_state.dart';

export 'package:switch_launcher/src/features/power/application/sleep_timer.dart'
    show SleepTimerNotifier, sleepTimerClockProvider, sleepTimerWarningProvider;

final powerPortProvider = Provider<PowerPort>((ref) {
  if (Platform.isLinux) return LinuxPower();
  if (Platform.isWindows) return WindowsPower();
  if (Platform.isMacOS) return MacOsPower();
  // Unknown platform: the menu still works, confirming reports why it cannot.
  return const UnsupportedPower();
});

final sleepTimerProvider =
    NotifierProvider<SleepTimerNotifier, SleepTimerState>(
      SleepTimerNotifier.new,
    );
