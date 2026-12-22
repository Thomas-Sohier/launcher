// macOS power backend: `pmset` for sleep, the System Events dictionary for the
// two shutdown intents. No helper or privileged binary is installed; the user
// gets the usual system authorisation dialog if the policy asks for one.
//
// Written from the documented CLI surface only: the launcher is not built or
// tested on macOS yet. Keep parity expectations in TODO.md until it runs on a
// real target.

import 'package:switch_launcher/src/features/power/application/command_power.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';

class MacOsPower extends CommandPower {
  MacOsPower({super.runner});

  @override
  List<String> commandFor(PowerAction action) => switch (action) {
    PowerAction.sleep => const ['pmset', 'sleepnow'],
    PowerAction.restart => const [
      'osascript',
      '-e',
      'tell application "System Events" to restart',
    ],
    PowerAction.powerOff => const [
      'osascript',
      '-e',
      'tell application "System Events" to shut down',
    ],
  };
}
