// MAKO frame generation: what Settings and the quick menu show of it.

import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';

const makoLoad = EnhancementOption.toggle(
  key: 'mako',
  label: 'Load MAKO in games',
  description: 'Needed before the game starts; the rest changes while playing',
  help: [
    ('MAKO has to be in place when the game starts. Once it is, frame '
        'generation can be changed, paused and resumed without leaving the '
        'game.'),
    'If a game no longer starts, turn this off before starting it again.',
  ],
  icon: Icons.layers_rounded,
);

const makoOutput = EnhancementOption(
  key: 'mako_output',
  label: 'Frame generation',
  description: 'A frame rate to reach, or a fixed multiplier',
  help: [
    ('A target (60, 90, 120 FPS or the screen’s rate): MAKO varies the frames it '
        'adds to reach it, up to ×3. For an even motion the game draws at most '
        'half of the target: 60 frames for 120.'),
    ('A multiplier (×2, ×3, ×4): every frame of the game gives that many on '
        'screen. ×2 is the most reliable start.'),
    ('The frame rate limit of the quick menu counts generated frames: at ×2 '
        'with a limit of 60, the game draws 30.'),
  ],
  icon: Icons.animation_rounded,
  choices: [
    EnhancementChoice('off', 'Off'),
    EnhancementChoice('screen', 'Screen rate'),
    EnhancementChoice('60', '60 FPS'),
    EnhancementChoice('90', '90 FPS'),
    EnhancementChoice('120', '120 FPS'),
    EnhancementChoice('144', '144 FPS'),
    EnhancementChoice('x2', '×2'),
    EnhancementChoice('x3', '×3'),
    EnhancementChoice('x4', '×4'),
  ],
  initial: 'x2',
  needs: makoLoad,
  live: true,
);

const makoQuality = EnhancementOption(
  key: 'mako_quality',
  label: 'Generation quality',
  description: 'Fewer artefacts, or less work for the GPU',
  help: [
    ('Quality reduces the artefacts of fast turns. Performance leaves more of '
        'the GPU to the game.'),
  ],
  icon: Icons.high_quality_rounded,
  choices: [
    EnhancementChoice('quality', 'Quality'),
    EnhancementChoice('balanced', 'Balanced'),
    EnhancementChoice('performance', 'Performance'),
    EnhancementChoice('extra-performance', 'Extra performance'),
  ],
  initial: 'balanced',
  needs: makoLoad,
  live: true,
);

const makoOverlay = EnhancementOption.toggle(
  key: 'mako_overlay',
  label: 'MAKO readings',
  description: 'Drawn and generated frames, over the game',
  help: [
    ('Shows separately the frames drawn by the game and those MAKO adds. Useful '
        'to check that generation works.'),
  ],
  icon: Icons.query_stats_rounded,
  needs: makoLoad,
  live: true,
);

const makoFlatpak = EnhancementOption.toggle(
  key: 'mako_flatpak',
  label: 'Flatpak applications too',
  description: 'Flatpak games and emulators',
  help: [
    ('A Flatpak application is isolated: it needs MAKO’s own extension, of the '
        'same version as its runtime (24.08, 25.08…).'),
    ('Every Flatpak application started from here is then concerned, not only '
        'games. Added to the quick menu, the setting can be changed for one '
        'game.'),
  ],
  icon: Icons.inventory_2_outlined,
  needs: makoLoad,
  globalOnly: true,
  requirement:
      'Not installed: download “MAKO-Renderer-…-flatpaks” from MAKO’s page, '
      'then install the version of your applications’ runtime.',
);

const makoSteam = EnhancementOption.toggle(
  key: 'mako_steam',
  label: 'MAKO in Steam games',
  description: 'Better chosen game by game, from the quick menu',
  help: [
    ('The launcher adds one command to the launch options of the game, before '
        'your own. It writes it when Steam is closed, after a copy of the '
        'file.'),
    ('Avoid it in online games: an anti-cheat may reject what is loaded into '
        'the game. Added to the quick menu, the setting can be changed for one '
        'game.'),
  ],
  icon: Icons.sports_esports_outlined,
  needs: makoLoad,
  globalOnly: true,
);

const mako = Enhancement(
  id: 'mako',
  name: 'MAKO',
  help: [
    ('MAKO adds computed frames between those the game draws. Motion looks '
        'smoother, for some GPU power and a little more input lag.'),
    ('It suits a game that already holds 40 FPS or more by itself: below that, '
        'the picture shows artefacts.'),
    ('It covers the games of your folders, those added by hand and emulators, '
        'if they use Vulkan (to choose in the emulator; Windows games do). '
        'Steam and Flatpak have their own switch.'),
  ],
  requirement:
      'Not installed: in Desktop mode, run the MAKO Renderer installer '
      '(mako-fg.app), then come back here.',
  options: [
    makoLoad,
    makoOutput,
    makoQuality,
    makoOverlay,
    makoSteam,
    makoFlatpak,
  ],
);
