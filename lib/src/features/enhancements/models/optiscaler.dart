// OptiScaler upscaling (FSR 3.1, FSR 2.2, XeSS, DLSS): what Settings, Game
// Config and the quick menu show of it.

import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';

const optiscalerUpscaler = EnhancementOption(
  key: 'optiscaler_upscaler',
  label: 'Upscaler',
  description: 'Temporal upscaler used by OptiScaler',
  help: [
    ('Chooses which upscaler OptiScaler runs when a game exposes DLSS, FSR '
        'or XeSS inputs (or via Luma in older games like Prey).'),
    ('FSR 3.1 runs natively in DX11 and is the best default on AMD handhelds. '
        'FSR 3.1 (DX12) bridges through DX11on12 to allow FSR 4 on supported '
        'GPUs.'),
    ('Set your TARGET resolution in the game settings (for example 1920×1200 '
        'or 2560×1600): OptiScaler renders lower internally and upscales while '
        'keeping the HUD sharp.'),
    ('Unlike Gamescope’s FSR filter (which expects a low in-game resolution), '
        'leave Gamescope’s scaling filter on Smooth (Linear) so you do not '
        'stack two upscalers.'),
  ],
  icon: Icons.high_quality_rounded,
  choices: [
    EnhancementChoice('auto', 'Automatic'),
    EnhancementChoice('fsr31', 'FSR 3.1'),
    EnhancementChoice('fsr31_12', 'FSR 3.1 (DX12)'),
    EnhancementChoice('fsr22', 'FSR 2.2'),
    EnhancementChoice('xess', 'XeSS'),
    EnhancementChoice('dlss', 'DLSS'),
  ],
  initial: 'auto',
);

const optiscalerQuality = EnhancementOption(
  key: 'optiscaler_ratio',
  label: 'Render ratio',
  description: 'Internal scaling ratio override',
  help: [
    ('Overrides the upscaler’s internal render scale ratio (same setting as '
        'in OptiScaler’s Insert menu).'),
    ('Set your TARGET resolution in the game settings (e.g. 1920×1200 or '
        '2560×1600): OptiScaler renders lower internally according to this '
        'ratio (e.g. 1.5× Quality) then upscales back up with a sharp HUD.'),
    ('Leave on Automatic to let the game or Luma choose the quality mode.'),
  ],
  icon: Icons.aspect_ratio_rounded,
  choices: [
    EnhancementChoice('auto', 'Automatic'),
    EnhancementChoice('1.0', 'Native AA (1.0×)'),
    EnhancementChoice('1.3', 'Ultra Quality (1.3×)'),
    EnhancementChoice('1.5', 'Quality (1.5×)'),
    EnhancementChoice('1.7', 'Balanced (1.7×)'),
    EnhancementChoice('2.0', 'Performance (2.0×)'),
    EnhancementChoice('3.0', 'Ultra Performance (3.0×)'),
  ],
  initial: 'auto',
);

const optiscalerSharpness = EnhancementOption(
  key: 'optiscaler_sharpness',
  label: 'OptiScaler sharpness',
  description: 'Edge sharpening after upscaling',
  help: [
    ('Overrides OptiScaler’s RCAS sharpening pass. Leave on Automatic to '
        'follow the game or OptiScaler.ini.'),
  ],
  icon: Icons.deblur_rounded,
  choices: [
    EnhancementChoice('auto', 'Automatic'),
    EnhancementChoice('off', 'Off'),
    EnhancementChoice('0.2', '20 %'),
    EnhancementChoice('0.4', '40 %'),
    EnhancementChoice('0.6', '60 %'),
    EnhancementChoice('0.8', '80 %'),
    EnhancementChoice('1.0', '100 %'),
  ],
  initial: 'auto',
);

const optiscalerFrameGen = EnhancementOption(
  key: 'optiscaler_frame_gen',
  label: 'OptiScaler frame gen',
  description: 'Built-in OptiScaler frame generation',
  help: [
    ('Selects OptiScaler’s internal frame generation backend (FGType in '
        'OptiScaler.ini).'),
    ('Leave this off (No FG or Automatic) when MAKO frame generation is '
        'enabled to avoid stacking two frame generators.'),
  ],
  icon: Icons.animation_rounded,
  advanced: true,
  choices: [
    EnhancementChoice('auto', 'Automatic'),
    EnhancementChoice('nofg', 'No FG'),
    EnhancementChoice('optifg', 'OptiFG'),
    EnhancementChoice('nukems', 'Nukem’s'),
  ],
  initial: 'auto',
);

const optiscalerOutputScaling = EnhancementOption(
  key: 'optiscaler_output_scaling',
  label: 'Output scaling',
  description: 'Post-upscale output resolution multiplier',
  help: [
    ('Scales the image after upscaling before sending it to the game window '
        '(OutputScaling in OptiScaler.ini).'),
    ('Leave on Automatic or Off unless you intentionally want supersampling '
        'or downsampling after FSR 3.1.'),
  ],
  icon: Icons.zoom_out_map_rounded,
  advanced: true,
  choices: [
    EnhancementChoice('auto', 'Automatic'),
    EnhancementChoice('off', 'Off'),
    EnhancementChoice('1.0', '1.0×'),
    EnhancementChoice('1.25', '1.25×'),
    EnhancementChoice('1.5', '1.5×'),
    EnhancementChoice('1.75', '1.75×'),
    EnhancementChoice('2.0', '2.0×'),
  ],
  initial: 'auto',
);

const optiscalerCas = EnhancementOption(
  key: 'optiscaler_cas',
  label: 'CAS sharpening',
  description: 'Contrast Adaptive Sharpening pass',
  help: [
    ('Enables or disables OptiScaler’s CAS pass in [CAS]. Leave on Automatic '
        'to follow OptiScaler.ini.'),
  ],
  icon: Icons.auto_fix_high_rounded,
  advanced: true,
  choices: [
    EnhancementChoice('auto', 'Automatic'),
    EnhancementChoice('on', 'On'),
    EnhancementChoice('off', 'Off'),
  ],
  initial: 'auto',
);

const optiscalerMipmapBias = EnhancementOption(
  key: 'optiscaler_mipmap_bias',
  label: 'Mipmap bias',
  description: 'Texture sharpness bias override',
  help: [
    ('Adjusts texture mipmap LOD bias to keep textures crisp when rendering '
        'at a lower internal resolution (negative values are sharper).'),
    ('Leave on Automatic to let OptiScaler pick a bias matching the ratio.'),
  ],
  icon: Icons.texture_rounded,
  advanced: true,
  choices: [
    EnhancementChoice('auto', 'Automatic'),
    EnhancementChoice('off', 'Off (0.0)'),
    EnhancementChoice('-0.5', '-0.5'),
    EnhancementChoice('-1.0', '-1.0'),
    EnhancementChoice('-1.5', '-1.5'),
  ],
  initial: 'auto',
);

const optiscalerOverlay = EnhancementOption(
  key: 'optiscaler_overlay',
  label: 'OptiScaler menu',
  description: 'In-game Insert overlay',
  help: [
    ('Controls whether the OptiScaler overlay can be opened with the Insert '
        'key inside the game.'),
    ('Turn it off once your settings are tuned if you never use it.'),
  ],
  icon: Icons.layers_outlined,
  advanced: true,
  choices: [
    EnhancementChoice('auto', 'Automatic'),
    EnhancementChoice('on', 'On'),
    EnhancementChoice('off', 'Off'),
  ],
  initial: 'auto',
);

const optiscalerShowFps = EnhancementOption(
  key: 'optiscaler_show_fps',
  label: 'Show FPS',
  description: 'In-game OptiScaler FPS counter',
  help: [
    ('Shows OptiScaler’s own FPS overlay inside the game so you can confirm '
        'visually that FSR 3 / OptiScaler is active.'),
  ],
  icon: Icons.speed_rounded,
  choices: [
    EnhancementChoice('auto', 'Automatic'),
    EnhancementChoice('on', 'On'),
    EnhancementChoice('off', 'Off'),
  ],
  initial: 'auto',
);

const optiscaler = Enhancement(
  id: 'optiscaler',
  name: 'OptiScaler',
  help: [
    ('OptiScaler replaces a game’s upscaler (DLSS, FSR, XeSS) with FSR 3.1, '
        'FSR 2.2 or XeSS. In older games such as Prey (2017), it pairs with '
        'Luma.'),
    ('Set your TARGET resolution in the game settings (for example 1920×1200 '
        'or 2560×1600): OptiScaler renders lower internally according to the '
        'chosen ratio (e.g. 1.5× Quality) then upscales while keeping the HUD '
        'sharp.'),
    ('Unlike Gamescope’s FSR filter (which expects a low in-game resolution), '
        'leave Gamescope’s scaling filter on Smooth (Linear) so you do not '
        'stack two upscalers.'),
    ('OptiScaler.ini changes apply the next time the game starts. Enable '
        '“Show FPS” to confirm in-game that OptiScaler is active.'),
    ('Leave OptiScaler’s own frame generation off when MAKO is enabled to '
        'avoid double frame generation.'),
  ],
  requirement:
      'Not installed for this game: place OptiScaler (dxgi.dll and '
      'OptiScaler.ini) next to the game executable.',
  options: [
    optiscalerUpscaler,
    optiscalerQuality,
    optiscalerSharpness,
    optiscalerFrameGen,
    optiscalerOutputScaling,
    optiscalerCas,
    optiscalerMipmapBias,
    optiscalerOverlay,
    optiscalerShowFps,
  ],
);
