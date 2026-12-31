// Unified labels, icons, value formatters and help bubbles shared by the Quick
// Menu, the Game Configuration page and the launch notice.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart'
    as mako_mod;
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart'
    as opti_mod;
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

/// Short name of the performance mode [id]; an unknown one is shown as is.
String quickModeLabel(AppStrings strings, String id) => switch (id) {
  'low-power' => strings.text('Eco'),
  'balanced' => strings.text('Balanced'),
  'performance' => strings.text('Perf'),
  'custom' => strings.customModeShort,
  _ => id,
};

const quickFilterLabels = <ScalingFilter, String>{
  ScalingFilter.linear: 'Smooth',
  ScalingFilter.nearest: 'Sharp pixels',
  ScalingFilter.fsr: 'FSR',
  ScalingFilter.nis: 'NIS',
  ScalingFilter.pixel: 'Pixel art',
};

const quickScalingModeLabels = <ScalingMode, String>{
  ScalingMode.auto: 'Automatic',
  ScalingMode.integer: 'Integer',
  ScalingMode.fit: 'Fit',
  ScalingMode.fill: 'Fill',
  ScalingMode.stretch: 'Stretch',
};

const quickStatsLabels = <PerfOverlayLevel, String>{
  PerfOverlayLevel.off: 'HUD hidden',
  PerfOverlayLevel.fps: 'FPS',
  PerfOverlayLevel.compact: 'Compact',
  PerfOverlayLevel.detail: 'Detailed',
};

String eppPreferenceLabel(AppStrings strings, String id) => switch (id) {
  'default' => strings.text('Default'),
  'power' => strings.text('Power saver'),
  'balance_power' => strings.text('Balanced power'),
  'balance_performance' => strings.text('Balanced perf'),
  'performance' => strings.text('Perf'),
  'custom' => strings.customModeShort,
  'dynamic' => strings.text('Dynamic'),
  _ => id,
};

String gyroModeLabel(AppStrings strings, GyroMode mode) => switch (mode) {
  GyroMode.off => strings.text('Off'),
  GyroMode.native => strings.text('Native'),
  GyroMode.asMouse => strings.text('Mouse'),
  GyroMode.asRightStick => strings.text('Right stick'),
};

String gyroActivationLabel(AppStrings strings, GyroActivation activation) =>
    switch (activation) {
      GyroActivation.always => strings.text('Always'),
      GyroActivation.holdL2 => strings.text('Hold L2'),
      GyroActivation.holdL1 => strings.text('Hold L1'),
      GyroActivation.holdPaddle => strings.text('Hold paddle'),
      GyroActivation.toggle => strings.text('Toggle'),
    };

const quickIcons = <QuickRow, IconData>{
  QuickRow.brightness: LucideIcons.sun,
  QuickRow.volume: LucideIcons.volume2,
  QuickRow.audioOutput: LucideIcons.speaker,
  QuickRow.wifi: LucideIcons.wifi,
  QuickRow.bluetooth: LucideIcons.bluetooth,
  QuickRow.airplane: LucideIcons.plane,
  QuickRow.wireGuard: LucideIcons.keyRound,
  QuickRow.nightLight: LucideIcons.moon,
  QuickRow.microphone: LucideIcons.mic,
  QuickRow.touchpad: LucideIcons.touchpad,
  QuickRow.gyroscope: LucideIcons.compass,
  QuickRow.virtualKeyboard: LucideIcons.space,
  QuickRow.scope: LucideIcons.gamepad2,
  QuickRow.refreshRate: LucideIcons.refreshCw,
  QuickRow.optimize: LucideIcons.leaf,
  QuickRow.gpuManual: LucideIcons.circuitBoard,
  QuickRow.halfRateShading: LucideIcons.blend,
  QuickRow.hdr: LucideIcons.sun,
  QuickRow.performance: LucideIcons.gauge,
  QuickRow.fpsLimit: LucideIcons.timer,
  QuickRow.scalingFilter: LucideIcons.ratio,
  QuickRow.overlay: LucideIcons.activity,
  QuickRow.advanced: LucideIcons.slidersHorizontal,
  QuickRow.tdp: LucideIcons.zap,
  QuickRow.gpuClock: LucideIcons.circuitBoard,
  QuickRow.cpuBoost: LucideIcons.rocket,
  QuickRow.smt: LucideIcons.cpu,
  QuickRow.cpuCores: LucideIcons.layoutGrid,
  QuickRow.epp: LucideIcons.leaf,
  QuickRow.sharpness: LucideIcons.aperture,
  QuickRow.gyroMode: LucideIcons.compass,
};

const quickRowLabels = <QuickRow, String>{
  QuickRow.brightness: 'Brightness',
  QuickRow.volume: 'Volume',
  QuickRow.audioOutput: 'Audio output',
  QuickRow.wifi: 'Wi-Fi',
  QuickRow.bluetooth: 'Bluetooth',
  QuickRow.airplane: 'Airplane',
  QuickRow.wireGuard: 'WireGuard',
  QuickRow.nightLight: 'Night light',
  QuickRow.microphone: 'Microphone',
  QuickRow.touchpad: 'Touchpad',
  QuickRow.gyroscope: 'Gyroscope',
  QuickRow.virtualKeyboard: 'Virtual keyboard',
  QuickRow.scope: 'Profile',
  QuickRow.performance: 'Mode',
  QuickRow.tdp: 'Power (TDP)',
  QuickRow.fpsLimit: 'Frame limit',
  QuickRow.refreshRate: 'Display refresh',
  QuickRow.optimize: 'Optimise this game',
  QuickRow.gpuManual: 'Manual GPU clock',
  QuickRow.gpuClock: 'GPU frequency',
  QuickRow.cpuBoost: 'CPU turbo boost',
  QuickRow.smt: 'SMT (multithreading)',
  QuickRow.halfRateShading: 'Half-rate shading',
  QuickRow.advanced: 'More settings',
  QuickRow.cpuCores: 'CPU cores',
  QuickRow.epp: 'Power preference (EPP)',
  QuickRow.gyroMode: 'Gyro mode',
  QuickRow.scalingFilter: 'Image filter',
  QuickRow.sharpness: 'Sharpness',
  QuickRow.overlay: 'Stats (MangoHud)',
  QuickRow.hdr: 'HDR',
};

IconData perfFieldIcon(PerfField field) => switch (field) {
  PerfField.performanceProfile => LucideIcons.gauge,
  PerfField.tdpWatts => LucideIcons.zap,
  PerfField.tdpBoostCapped => LucideIcons.zap,
  PerfField.tdpSpptWatts => LucideIcons.zap,
  PerfField.tdpFpptWatts => LucideIcons.zap,
  PerfField.thermalLimitC => LucideIcons.gauge,
  PerfField.autoTdpEnabled => LucideIcons.gauge,
  PerfField.autoTdpMinWatts => LucideIcons.zap,
  PerfField.gpuClockMhz => LucideIcons.circuitBoard,
  PerfField.gpuClockMinMhz => LucideIcons.circuitBoard,
  PerfField.cpuBoost => LucideIcons.rocket,
  PerfField.cpuMaxFreqMhz => LucideIcons.cpu,
  PerfField.smtEnabled => LucideIcons.cpu,
  PerfField.cpuCores => LucideIcons.layoutGrid,
  PerfField.cpuAffinityCores => LucideIcons.layoutGrid,
  PerfField.epp => LucideIcons.leaf,
  PerfField.fpsLimit => LucideIcons.timer,
  PerfField.refreshRate => LucideIcons.refreshCw,
  PerfField.scalingMode => LucideIcons.fullscreen,
  PerfField.scalingFilter => LucideIcons.ratio,
  PerfField.sharpness => LucideIcons.aperture,
  PerfField.displayScalePercent => LucideIcons.zoomIn,
  PerfField.renderScalePercent => LucideIcons.image,
  PerfField.vramLimitMb => LucideIcons.circuitBoard,
  PerfField.allowTearing => LucideIcons.refreshCwOff,
  PerfField.vrs => LucideIcons.blend,
  PerfField.perfOverlayLevel => LucideIcons.activity,
};

String perfFieldLabel(PerfField field) => switch (field) {
  PerfField.performanceProfile => 'Mode',
  PerfField.tdpWatts => 'Power (TDP)',
  PerfField.tdpBoostCapped => 'TDP boost cap',
  PerfField.tdpSpptWatts => 'Slow PPT (sPPT)',
  PerfField.tdpFpptWatts => 'Fast PPT (fPPT)',
  PerfField.thermalLimitC => 'Thermal limit',
  PerfField.autoTdpEnabled => 'Auto-TDP',
  PerfField.autoTdpMinWatts => 'Auto-TDP min',
  PerfField.gpuClockMhz => 'GPU clock',
  PerfField.gpuClockMinMhz => 'GPU min clock',
  PerfField.cpuBoost => 'CPU boost',
  PerfField.cpuMaxFreqMhz => 'CPU max frequency',
  PerfField.smtEnabled => 'SMT (threads)',
  PerfField.cpuCores => 'CPU cores',
  PerfField.cpuAffinityCores => 'CPU affinity',
  PerfField.epp => 'Power preference (EPP)',
  PerfField.fpsLimit => 'FPS limit',
  PerfField.refreshRate => 'Screen refresh rate',
  PerfField.scalingMode => 'Scaling mode',
  PerfField.scalingFilter => 'Image',
  PerfField.sharpness => 'Sharpness',
  PerfField.displayScalePercent => 'Display scale',
  PerfField.renderScalePercent => 'Render resolution',
  PerfField.vramLimitMb => 'VRAM limit',
  PerfField.allowTearing => 'Allow tearing',
  PerfField.vrs => 'VRS',
  PerfField.perfOverlayLevel => 'Stats',
};

/// Shared help bubble for a [PerfField]; null when no extra explanation exists.
HelpBubbleState? perfFieldHelp(PerfField field) => switch (field) {
  PerfField.cpuBoost => const HelpBubbleState('CPU boost', [
    'Lets the processor jump above its base clock for short bursts of speed.',
    'Turning it off reduces power draw, heat and fan noise, and leaves more of the TDP budget for the GPU in graphics-heavy games.',
    'Keep it on for CPU-bound games, emulation or shader compilation.',
  ], note: 'Saved per game and restored automatically when you leave it.'),
  PerfField.smtEnabled => const HelpBubbleState('SMT (threads)', [
    'Simultaneous Multithreading exposes two logical threads per physical CPU core.',
    'Turning it off keeps only physical cores active, which can reduce power draw and produce steadier frame times in older games or some emulators.',
    'Keep it on for modern multi-threaded games and shader compilation.',
  ], note: 'Changes the online core count; saved per game and restored on exit.'),
  PerfField.cpuCores => const HelpBubbleState('CPU cores', [
    'Limits how many logical CPU cores stay online while playing.',
    'Disabling unused cores in lightly threaded or older games can lower idle power draw and concentrate the TDP budget on the remaining cores and the GPU.',
    'At least two cores remain active so the system stays responsive.',
  ], note: 'Saved per game and restored automatically when you leave it.'),
  PerfField.cpuAffinityCores => const HelpBubbleState('CPU affinity', [
    'Assigns the game process to a fixed number of physical CPU cores without toggling kernel hotplug.',
    'Useful for older games or emulators that run more steadily on fewer cores while keeping the rest of the system responsive.',
  ], note: 'Applies the next time the game starts.'),
  PerfField.epp => const HelpBubbleState('Power preference (EPP)', [
    'Hints the CPU frequency governor (amd_pstate_epp) how aggressively to boost clocks.',
    'Power saver keeps clocks lower for better battery life; Performance favours responsiveness and higher clocks.',
  ], note: 'Saved per game and restored automatically when you leave it.'),
  PerfField.tdpWatts => const HelpBubbleState('Power (TDP)', [
    'Sets the power limit in watts while the Custom profile is active.',
    'Lower values extend battery life and keep temperatures down; higher values unlock more sustained CPU/GPU performance.',
  ], note: 'Saved per game and restored automatically when you leave it.'),
  PerfField.tdpBoostCapped => const HelpBubbleState('Cap TDP boost spikes', [
    'Limits short-term slow and fast power boosts to SPL+2 W and SPL+5 W.',
    'Reduces sudden fan ramps and heat spikes without lowering sustained TDP.',
  ]),
  PerfField.tdpSpptWatts => const HelpBubbleState('Slow boost (sPPT)', [
    'Maximum power the APU can sustain for a few minutes before settling at TDP.',
    'Must stay at or above TDP and at or below fast boost.',
  ]),
  PerfField.tdpFpptWatts => const HelpBubbleState('Fast boost (fPPT)', [
    'Peak power the APU can draw for a few seconds during sudden load spikes.',
    'Lowering it trims fan spikes and improves battery stability.',
  ]),
  PerfField.thermalLimitC => const HelpBubbleState('Thermal limit', [
    'Target APU temperature ceiling in °C.',
    'Lowering it keeps the console cooler and quieter at the cost of earlier throttling.',
  ]),
  PerfField.autoTdpEnabled => const HelpBubbleState('Auto-TDP', [
    'Dynamically lowers or raises TDP during gameplay to hold your FPS limit.',
    'Set an FPS limit first so Auto-TDP has a target to track.',
  ]),
  PerfField.autoTdpMinWatts => const HelpBubbleState('Auto-TDP min power', [
    'Lowest power limit in watts that Auto-TDP is allowed to drop to.',
    'Raise it if light scenes or menus feel sluggish.',
  ]),
  PerfField.gpuClockMhz => const HelpBubbleState(
    'GPU clock',
    [
      'Pins the GPU to a fixed frequency in MHz, or leaves it to Automatic so the driver scales clocks as needed.',
      'Fixing a moderate clock can prevent micro-stutters and leave more TDP headroom for the CPU.',
    ],
    note:
        'Some hardware enforces a minimum manual clock higher than Automatic.',
  ),
  PerfField.gpuClockMinMhz => const HelpBubbleState('Min GPU clock', [
    'Sets a minimum GPU clock floor in MHz while manual GPU clock is active.',
    'Helps prevent sudden clock drops and stutter in lighter scenes.',
  ]),
  PerfField.cpuMaxFreqMhz => const HelpBubbleState('Max CPU clock', [
    'Caps the maximum CPU frequency in MHz across online cores.',
    'Useful to save battery or leave more TDP headroom for the GPU.',
  ]),
  PerfField.vramLimitMb => const HelpBubbleState('VRAM limit', [
    'Sets the VRAM budget reported to games at launch (DXVK and Mesa).',
    'Useful on AMD APUs in BIOS Auto mode when a game misreads available video memory.',
  ], note: 'Applies the next time the game starts.'),
  PerfField.fpsLimit => const HelpBubbleState('FPS limit', [
    'Caps how many frames per second the game outputs (Gamescope frame limiter).',
    'A lower cap saves battery, lowers heat and smooths out uneven frame times. When MAKO frame generation is on, this limit counts generated frames too.',
    'The screen follows the limit. Where a faster rate is needed it is shown next to the limit, for example 48 FPS · 144 Hz: on battery, 30 or 60 FPS cost less.',
  ], note: 'Saved per game and restored automatically when you leave it.'),
  PerfField.refreshRate => const HelpBubbleState('Screen refresh rate', [
    'Sets the physical refresh rate of the screen in Hz (for example 60 Hz or 144 Hz).',
    'This is separate from the FPS limit: motion is smoothest at a multiple of it, for example 60 Hz for 30 or 60 FPS, 144 Hz for 48 or 72 FPS.',
    'On battery, prefer 60 Hz: the screen draws less.',
  ], note: 'Saved per game and restored automatically when you leave it.'),
  PerfField.sharpness => const HelpBubbleState('Sharpness', [
    'Controls edge sharpening applied by the FSR and NIS scaling filters.',
    'Has no visible effect when another scaling filter is active.',
  ]),
  PerfField.renderScalePercent => const HelpBubbleState(
    'Render resolution',
    [
      'The size a Steam game draws in; gamescope enlarges the picture to the screen.',
      'Fewer pixels ask less of the graphics processor: the same frame rate holds with fewer watts.',
      'Choose FSR as image filter to keep the picture sharp. The game may also need the new size in its own settings.',
    ],
    note:
        'Applies the next time the game starts. Games started without Steam keep the size of the screen.',
  ),
  PerfField.displayScalePercent => const HelpBubbleState('Display scale', [
    'Passes toolkit scaling environment variables (QT_SCALE_FACTOR, GDK_SCALE, GDK_DPI_SCALE) when starting this app or game.',
    'Useful for desktop apps or launchers that draw too small on high-DPI displays.',
  ], note: 'Applies the next time the app starts (not live).'),
  _ => null,
};

/// Help bubble for an enhancement system (status/install instructions).
HelpBubbleState enhancementSystemHelp(
  Enhancement system,
  EnhancementGaps missing,
) => HelpBubbleState(
  system.name,
  system.help,
  note: missing.containsKey(system.id) ? system.requirement : null,
);

/// Help bubble for an enhancement option.
HelpBubbleState enhancementOptionHelp(
  EnhancementOption option,
  EnhancementGaps missing,
) => HelpBubbleState(
  option.label,
  option.help,
  note: option.isMissing(missing)
      ? option.requirement
      : option.live
      ? 'Can be changed while playing.'
      : 'Applies the next time a game starts.',
);

/// Help explanation for a quick menu item; null when the row has no help.
HelpBubbleState? quickRowHelp(
  QuickItem item, [
  EnhancementGaps missing = const {},
]) => switch (item) {
  QuickRow.cpuBoost => perfFieldHelp(PerfField.cpuBoost),
  QuickRow.smt => perfFieldHelp(PerfField.smtEnabled),
  QuickRow.cpuCores => perfFieldHelp(PerfField.cpuCores),
  QuickRow.epp => perfFieldHelp(PerfField.epp),
  QuickRow.tdp => perfFieldHelp(PerfField.tdpWatts),
  QuickRow.gpuManual ||
  QuickRow.gpuClock => perfFieldHelp(PerfField.gpuClockMhz),
  QuickRow.fpsLimit => perfFieldHelp(PerfField.fpsLimit),
  QuickRow.refreshRate => perfFieldHelp(PerfField.refreshRate),
  QuickRow.optimize => const HelpBubbleState(
    'Optimise this game',
    [
      'Looks for the lowest power limit that keeps the game at its frame limit, two watts at a time.',
      'Choose the frame limit first, press A, close the menu and play a demanding scene for a few minutes. Opening a menu starts the current step again.',
      'Press A again to stop: the former settings come back.',
    ],
    note:
        'The result is saved in the profile of the game. In a heavier scene, one or two more watts may be needed.',
  ),
  QuickSectionToggle.mako => enhancementSystemHelp(mako_mod.mako, missing),
  QuickSectionToggle.optiscaler => enhancementSystemHelp(
    opti_mod.optiscaler,
    missing,
  ),
  QuickRow.sharpness => perfFieldHelp(PerfField.sharpness),
  QuickPin(:final option) => enhancementOptionHelp(option, missing),
  _ => null,
};

/// Formats a [PerfField] value using the unified Quick Menu vocabulary.
String formatPerfFieldValue(
  PerfField field,
  Object? value,
  AppStrings strings,
) {
  if (value == null) return strings.text('Automatic');
  return switch (field) {
    PerfField.performanceProfile => quickModeLabel(strings, value as String),
    PerfField.tdpWatts ||
    PerfField.tdpSpptWatts ||
    PerfField.tdpFpptWatts ||
    PerfField.autoTdpMinWatts => '$value W',
    PerfField.thermalLimitC => '$value °C',
    PerfField.gpuClockMhz => '$value MHz',
    PerfField.gpuClockMinMhz || PerfField.cpuMaxFreqMhz =>
      value == 0 ? strings.text('Automatic') : '$value MHz',
    PerfField.vramLimitMb =>
      value == 0
          ? strings.text('Automatic')
          : _formatVramMb(value as int, strings),
    PerfField.cpuBoost ||
    PerfField.smtEnabled ||
    PerfField.allowTearing ||
    PerfField.tdpBoostCapped ||
    PerfField.autoTdpEnabled => strings.text(value == true ? 'On' : 'Off'),
    PerfField.cpuAffinityCores =>
      value == 0
          ? strings.text('All cores')
          : '$value ${strings.text(value == 1 ? 'core' : 'cores')}',
    PerfField.cpuCores => '$value',
    PerfField.epp => eppPreferenceLabel(strings, value as String),
    PerfField.fpsLimit => value == 0 ? strings.text('No limit') : '$value FPS',
    PerfField.refreshRate => value == 0 ? strings.text('Dynamic') : '$value Hz',
    PerfField.scalingMode => strings.text(
      quickScalingModeLabels[value as ScalingMode] ?? 'Automatic',
    ),
    PerfField.scalingFilter => strings.text(
      quickFilterLabels[value as ScalingFilter] ?? '',
    ),
    PerfField.sharpness => '$value',
    PerfField.displayScalePercent || PerfField.renderScalePercent => '$value %',
    PerfField.vrs => switch (value as VrsMode) {
      VrsMode.off => strings.text('Off'),
      VrsMode.x2 => '×2',
    },
    PerfField.perfOverlayLevel => strings.text(
      quickStatsLabels[value as PerfOverlayLevel] ?? 'HUD hidden',
    ),
  };
}

/// Formats a VRAM cap in MB as GB/Go (`6144` → `6 GB` / `6 Go`, `6656` →
/// `6.5 GB` / `6,5 Go`).
String _formatVramMb(int mb, AppStrings strings) {
  final unit = strings.isFrench ? 'Go' : 'GB';
  if (mb % 1024 == 0) return '${mb ~/ 1024} $unit';
  final formatted = (mb / 1024).toStringAsFixed(1);
  return '${strings.isFrench ? formatted.replaceAll('.', ',') : formatted} $unit';
}

/// Formats an [EnhancementOption] value id for display.
String formatEnhancementValue(
  EnhancementOption option,
  String id,
  AppStrings strings,
) {
  final choice = option.choices.where((c) => c.id == id).firstOrNull;
  return strings.text(choice?.label ?? id);
}

/// Why the machine cannot apply [field] (AppStrings key): the one wording of
/// the quick menu and of the game configuration.
String perfUnavailableReason(PerfField field, DisplayPerfState display) =>
    switch (field) {
      PerfField.refreshRate when display.refreshRate != null =>
        'The rates of this screen are not known',
      PerfField.refreshRate when display.screenRates.isNotEmpty =>
        'The current rate cannot be read',
      PerfField.fpsLimit ||
      PerfField.refreshRate ||
      PerfField.scalingFilter ||
      PerfField.scalingMode ||
      PerfField.sharpness ||
      PerfField.renderScalePercent ||
      PerfField.allowTearing => 'Not available without gamescope',
      PerfField.perfOverlayLevel => 'Not available: MangoHud is not running',
      PerfField.vrs => 'Not available in this session',
      _ => 'Not available on this machine',
    };

/// The same for the HDR switch.
const hdrUnavailableReason = 'Not available on this screen';
