// Linux power backend: logind owns the privileges, we only ask.
//
// `systemctl` forwards the request to logind, which authorises it through
// polkit — the launcher never needs sudo or a setuid helper. `--no-ask-password`
// makes a missing/denied rule fail fast instead of waiting on a prompt no
// kiosk can answer; `--no-block` returns as soon as the job is queued (the
// launcher is killed by the shutdown anyway), while refusals still surface as
// a non-zero exit with their reason on stderr.
//
// The kiosk rule lives in `deploy/polkit/50-switch-launcher.rules`.

import 'package:switch_launcher/src/features/power/application/command_power.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';

class LinuxPower extends CommandPower {
  LinuxPower({super.runner});

  @override
  List<String> commandFor(PowerAction action) => switch (action) {
    PowerAction.sleep => const [
      'systemctl',
      'suspend',
      '--no-ask-password',
      '--no-block',
    ],
    PowerAction.restart => const [
      'systemctl',
      'reboot',
      '--no-ask-password',
      '--no-block',
    ],
    PowerAction.powerOff => const [
      'systemctl',
      'poweroff',
      '--no-ask-password',
      '--no-block',
    ],
  };
}
