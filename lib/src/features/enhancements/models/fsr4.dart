// FSR 4 through Proton: what Settings and the quick menu show of it.

import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';

const fsr4Upgrade = EnhancementOption.toggle(
  key: 'fsr4',
  label: 'Replace FSR 3.1 with FSR 4',
  description: 'In Windows games that offer FSR 3.1',
  help: [
    ('Proton downloads the FSR 4 library and hands it to the game in place of '
        'its own FSR 3.1.'),
    ('Then turn FSR on in the game’s own graphics settings: a game without '
        'FSR 3.1 does not change.'),
  ],
  icon: Icons.auto_awesome_rounded,
);

const fsr4Indicator = EnhancementOption.toggle(
  key: 'fsr4_indicator',
  label: 'Show the FSR indicator',
  description: 'A mark in the game tells which version is running',
  help: [
    ('FSR writes its version in a corner of the picture: the simplest way to '
        'check that FSR 4 really is running.'),
    'Turn it off once you have checked.',
  ],
  icon: Icons.verified_rounded,
  needs: fsr4Upgrade,
);

const fsr4Steam = EnhancementOption.toggle(
  key: 'fsr4_steam',
  label: 'FSR 4 in Steam games',
  description: 'Those that use GE-Proton',
  help: [
    ('The launcher adds one command to the launch options of the game, before '
        'your own. It writes it when Steam is closed, after a copy of the '
        'file.'),
    'Choose GE-Proton in Steam: properties of the game, Compatibility.',
  ],
  icon: Icons.sports_esports_outlined,
  needs: fsr4Upgrade,
  globalOnly: true,
);

const fsr4 = Enhancement(
  id: 'fsr4',
  name: 'FSR 4',
  help: [
    ('The game draws a smaller picture and FSR 4 rebuilds it at the size of the '
        'screen: a sharper picture than FSR 3.1, or more frames for the same '
        'picture.'),
    ('It covers the Windows games of your folders and those added by hand. '
        'Steam games have their own switch.'),
  ],
  requirement:
      'FSR 4 goes through umu-run: install it, then write '
      'exe_runner = "umu-run" in config.toml.',
  options: [fsr4Upgrade, fsr4Indicator, fsr4Steam],
);
