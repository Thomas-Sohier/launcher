// Windows power backend: `shutdown.exe` for restart/shutdown, `powrprof` for
// sleep. Both are shipped with Windows, so nothing has to be installed.
//
// Sleep caveat: `SetSuspendState 0,1,0` asks for S3 *and* disables wake
// events; if hibernation is enabled on the machine Windows may hibernate
// instead of sleeping. Validate on a real target before claiming parity with
// the Linux backend (see TODO.md).

import 'package:switch_launcher/src/features/power/application/command_power.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';

class WindowsPower extends CommandPower {
  WindowsPower({super.runner});

  @override
  List<String> commandFor(PowerAction action) => switch (action) {
    PowerAction.sleep => const [
      'rundll32.exe',
      'powrprof.dll,SetSuspendState',
      '0,1,0',
    ],
    // /t 0: no grace delay — a console UI is not supposed to survive its own
    // power off, and the launcher would be killed mid-call anyway.
    PowerAction.restart => const ['shutdown.exe', '/r', '/t', '0'],
    PowerAction.powerOff => const ['shutdown.exe', '/s', '/t', '0'],
  };
}
