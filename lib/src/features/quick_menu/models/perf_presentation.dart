// Unified labels, icons, value formatters and help bubbles shared by the Quick
// Menu, the Game Configuration page and the launch notice.

import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart'
    as mako_mod;
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart'
    as opti_mod;
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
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
  QuickRow.brightness: Icons.light_mode_rounded,
  QuickRow.volume: Icons.volume_up_rounded,
  QuickRow.audioOutput: Icons.speaker_rounded,
  QuickRow.wifi: Icons.wifi_rounded,
  QuickRow.bluetooth: Icons.bluetooth_rounded,
  QuickRow.airplane: Icons.airplanemode_active_rounded,
  QuickRow.touchpad: Icons.touch_app_rounded,
  QuickRow.gyroscope: Icons.screen_rotation_rounded,
  QuickRow.performance: Icons.speed_rounded,
  QuickRow.fpsLimit: Icons.timer_rounded,
  QuickRow.scalingFilter: Icons.aspect_ratio_rounded,
  QuickRow.overlay: Icons.monitor_heart_rounded,
  QuickRow.mako: Icons.animation_rounded,
  QuickRow.optiscaler: Icons.high_quality_rounded,
  QuickRow.advanced: Icons.tune_rounded,
  QuickRow.tdp: Icons.bolt_rounded,
  QuickRow.gpuClock: Icons.developer_board_rounded,
  QuickRow.cpuBoost: Icons.rocket_launch_rounded,
  QuickRow.smt: Icons.memory_rounded,
  QuickRow.cpuCores: Icons.grid_view_rounded,
  QuickRow.epp: Icons.energy_savings_leaf_rounded,
  QuickRow.sharpness: Icons.deblur_rounded,
  QuickRow.gyroMode: Icons.screen_rotation_rounded,
};

const quickRowLabels = <QuickRow, String>{
  QuickRow.brightness: 'Brightness',
  QuickRow.volume: 'Volume',
  QuickRow.audioOutput: 'Audio output',
  QuickRow.wifi: 'Wi-Fi',
  QuickRow.bluetooth: 'Bluetooth',
  QuickRow.airplane: 'Airplane',
  QuickRow.touchpad: 'Touchpad',
  QuickRow.gyroscope: 'Gyroscope',
  QuickRow.performance: 'Mode',
  QuickRow.fpsLimit: 'FPS limit',
  QuickRow.scalingFilter: 'Image',
  QuickRow.overlay: 'Stats',
  QuickRow.mako: 'MAKO',
  QuickRow.optiscaler: 'OptiScaler',
  QuickRow.advanced: 'Advanced',
  QuickRow.tdp: 'Power (TDP)',
  QuickRow.gpuClock: 'GPU clock',
  QuickRow.cpuBoost: 'CPU boost',
  QuickRow.smt: 'SMT (threads)',
  QuickRow.cpuCores: 'CPU cores',
  QuickRow.epp: 'Power preference (EPP)',
  QuickRow.sharpness: 'Sharpness',
  QuickRow.gyroMode: 'Gyro mode',
};

IconData perfFieldIcon(PerfField field) => switch (field) {
  PerfField.performanceProfile => Icons.speed_rounded,
  PerfField.tdpWatts => Icons.bolt_rounded,
  PerfField.gpuClockMhz => Icons.developer_board_rounded,
  PerfField.cpuBoost => Icons.rocket_launch_rounded,
  PerfField.smtEnabled => Icons.memory_rounded,
  PerfField.cpuCores => Icons.grid_view_rounded,
  PerfField.cpuAffinityCores => Icons.grid_view_rounded,
  PerfField.epp => Icons.energy_savings_leaf_rounded,
  PerfField.fpsLimit => Icons.timer_rounded,
  PerfField.refreshRate => Icons.refresh_rounded,
  PerfField.scalingMode => Icons.fit_screen_rounded,
  PerfField.scalingFilter => Icons.aspect_ratio_rounded,
  PerfField.sharpness => Icons.deblur_rounded,
  PerfField.displayScalePercent => Icons.zoom_in_rounded,
  PerfField.allowTearing => Icons.sync_disabled_rounded,
  PerfField.vrs => Icons.gradient_rounded,
  PerfField.perfOverlayLevel => Icons.monitor_heart_rounded,
};

String perfFieldLabel(PerfField field) => switch (field) {
  PerfField.performanceProfile => 'Mode',
  PerfField.tdpWatts => 'Power (TDP)',
  PerfField.gpuClockMhz => 'GPU clock',
  PerfField.cpuBoost => 'CPU boost',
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
  PerfField.gpuClockMhz => const HelpBubbleState(
    'GPU clock',
    [
      'Pins the GPU to a fixed frequency in MHz, or leaves it to Automatic so the driver scales clocks as needed.',
      'Fixing a moderate clock can prevent micro-stutters and leave more TDP headroom for the CPU.',
    ],
    note:
        'Some hardware enforces a minimum manual clock higher than Automatic.',
  ),
  PerfField.fpsLimit => const HelpBubbleState('FPS limit', [
    'Caps how many frames per second the game outputs (Gamescope frame limiter).',
    'A lower cap saves battery, lowers heat and smooths out uneven frame times. When MAKO frame generation is on, this limit counts generated frames too.',
  ], note: 'Saved per game and restored automatically when you leave it.'),
  PerfField.refreshRate => const HelpBubbleState('Screen refresh rate', [
    'Sets the physical refresh rate of the screen in Hz (for example 60 Hz or 144 Hz).',
    'This is separate from the FPS limit: choose a multiple of your FPS limit (e.g. 60 Hz for 30 or 60 FPS, 120 Hz for 40 or 60 FPS) for the smoothest motion.',
  ], note: 'Saved per game and restored automatically when you leave it.'),
  PerfField.sharpness => const HelpBubbleState('Sharpness', [
    'Controls edge sharpening applied by the FSR and NIS scaling filters.',
    'Has no visible effect when another scaling filter is active.',
  ]),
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
  QuickRow.gpuClock => perfFieldHelp(PerfField.gpuClockMhz),
  QuickRow.fpsLimit => perfFieldHelp(PerfField.fpsLimit),
  QuickRow.mako ||
  QuickSectionToggle.mako => enhancementSystemHelp(mako_mod.mako, missing),
  QuickRow.optiscaler || QuickSectionToggle.optiscaler => enhancementSystemHelp(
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
    PerfField.tdpWatts => '$value W',
    PerfField.gpuClockMhz => '$value MHz',
    PerfField.cpuBoost ||
    PerfField.smtEnabled ||
    PerfField.allowTearing => strings.text(value == true ? 'On' : 'Off'),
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
    PerfField.displayScalePercent => '$value %',
    PerfField.vrs => switch (value as VrsMode) {
      VrsMode.off => strings.text('Off'),
      VrsMode.x2 => '×2',
    },
    PerfField.perfOverlayLevel => strings.text(
      quickStatsLabels[value as PerfOverlayLevel] ?? 'HUD hidden',
    ),
  };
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
