// Labels, descriptions, help bubbles and formatters for the Game Configuration
// page.

import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_items.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

export 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart'
    show formatEnhancementValue, formatPerfFieldValue;

/// Name of [field] on this page. The quick menu has its own, shorter ones.
String gameConfigFieldLabel(PerfField field) => switch (field) {
  PerfField.performanceProfile => 'Power mode',
  PerfField.tdpBoostCapped => 'Cap TDP boost spikes',
  PerfField.tdpSpptWatts => 'Slow boost (sPPT)',
  PerfField.tdpFpptWatts => 'Fast boost (fPPT)',
  PerfField.autoTdpMinWatts => 'Auto-TDP min power',
  PerfField.gpuClockMinMhz => 'Min GPU clock',
  PerfField.cpuMaxFreqMhz => 'Max CPU clock',
  PerfField.refreshRate => 'Screen refresh',
  PerfField.cpuBoost => 'CPU turbo boost',
  PerfField.smtEnabled => 'SMT (multithreading)',
  PerfField.scalingFilter => 'Image filter',
  PerfField.perfOverlayLevel => 'Stats (MangoHud)',
  PerfField.vrs => 'Variable rate shading',
  _ => perfFieldLabel(field),
};

/// Description shown beneath [field] on this page, or null when omitted.
String? gameConfigFieldDescription(PerfField field) => switch (field) {
  PerfField.autoTdpEnabled => 'Adjusts TDP dynamically to hold the FPS target',
  PerfField.autoTdpMinWatts => 'Lowest power limit Auto-TDP can drop to',
  PerfField.tdpBoostCapped => 'Smooths power spikes (SPL+2 W / SPL+5 W)',
  PerfField.thermalLimitC => 'Target APU temperature ceiling',
  PerfField.cpuMaxFreqMhz => 'Caps the maximum CPU clock frequency',
  PerfField.gpuClockMinMhz => 'Minimum GPU clock floor in manual mode',
  PerfField.cpuBoost => 'Turning it off saves battery in light games',
  PerfField.smtEnabled => 'Worth turning off for some emulators',
  PerfField.cpuCores => 'Limits how many logical CPU cores stay online',
  PerfField.cpuAffinityCores =>
    'Physical cores assigned to the game process (no kernel hotplug)',
  PerfField.epp => 'Hints the CPU frequency governor (amd_pstate_epp)',
  PerfField.sharpness => 'Used by FSR and NIS scaling filters',
  PerfField.renderScalePercent =>
    'Fewer pixels, fewer watts: best with the FSR image filter. Steam games, at the next start',
  PerfField.displayScalePercent =>
    'Toolkit UI scale (QT/GDK, 100–250 %) applied at launch; does not change Gamescope render resolution',
  _ => null,
};

/// Name of [option] on this page.
String gameConfigOptionLabel(EnhancementOption option) => switch (option) {
  optiscalerUpscaler => 'Upscaling engine',
  optiscalerQuality => 'Resolution ratio',
  makoLoad => 'Enable MAKO',
  makoOutput => 'Multiplier',
  _ => option.label,
};

/// Description shown beneath [option] on this page.
String gameConfigOptionDescription(EnhancementOption option) =>
    identical(option, makoLoad)
    ? 'Frame generation controlled live from the quick menu'
    : option.description;

const _paddleLabels = <String, String>{
  'LeftPaddle1': 'Left paddle (L4)',
  'LeftPaddle2': 'Left paddle (L5)',
  'RightPaddle1': 'Right paddle (R4)',
  'RightPaddle2': 'Right paddle (R5)',
  'RightPaddle3': 'Right paddle 3',
};

/// Display label of a back-paddle button.
String gameConfigPaddleLabel(String paddle) => _paddleLabels[paddle] ?? paddle;

/// Performance rows drawn as switches.
const togglePerfFields = {
  PerfField.cpuBoost,
  PerfField.smtEnabled,
  PerfField.allowTearing,
  PerfField.tdpBoostCapped,
  PerfField.autoTdpEnabled,
};

/// Performance rows drawn as segments, one per value.
const segmentedPerfFields = {
  PerfField.performanceProfile,
  PerfField.renderScalePercent,
  PerfField.scalingFilter,
  PerfField.scalingMode,
  PerfField.vrs,
  PerfField.perfOverlayLevel,
};

/// The help bubble of [item] (+); null when its line says it all.
HelpBubbleState? gameConfigItemHelp(
  GameConfigItem item,
  EnhancementGaps missing,
) => switch (item) {
  GameConfigPerfItem(:final field) => perfFieldHelp(field),
  GameConfigGpuManualItem() => perfFieldHelp(PerfField.gpuClockMhz),
  GameConfigVramManualItem() => perfFieldHelp(PerfField.vramLimitMb),
  GameConfigEnhancementItem(:final option) => enhancementOptionHelp(
    option,
    missing,
  ),
  GameConfigEnhancementStatusItem(:final system) => enhancementSystemHelp(
    system,
    missing,
  ),
  GameConfigOverrideItem(:final entry) => gameConfigItemHelp(
    entry.target,
    missing,
  ),
  _ => null,
};

/// Name of a target on the control that chooses it.
String gamepadTargetChoiceLabel(GamepadTarget target) => switch (target) {
  GamepadTarget.ds5 => 'DualSense (Gyro)',
  _ => gamepadTargetLabel(target),
};

String gamepadTargetLabel(GamepadTarget target) => switch (target) {
  GamepadTarget.xb360 => 'Xbox 360',
  GamepadTarget.ds5 => 'DualSense',
};

/// Short name of a gyro mode, one per segment.
String gameConfigGyroModeLabel(AppStrings strings, GyroMode mode) =>
    switch (mode) {
      GyroMode.off => strings.text('Off'),
      GyroMode.asRightStick => strings.text('R stick'),
      _ => gyroModeLabel(strings, mode),
    };

/// Short name of a gyro activation, one per segment.
String gameConfigGyroActivationLabel(
  AppStrings strings,
  GyroActivation activation,
) => switch (activation) {
  GyroActivation.holdL2 => strings.text('L2 aim'),
  GyroActivation.holdL1 => strings.text('L1 aim'),
  GyroActivation.holdPaddle => strings.text('Paddle'),
  _ => gyroActivationLabel(strings, activation),
};

/// [value] of [field] in the words of this page.
String formatGameConfigField(
  PerfField field,
  Object? value,
  AppStrings strings,
) => switch ((field, value)) {
  (PerfField.fpsLimit, 0) => strings.text('Unlimited'),
  (PerfField.fpsLimit, final int fps) => '$fps ${strings.frameUnit}',
  (_, final bool on) => strings.switchState(on: on),
  (_, ScalingFilter.linear) => strings.text('Linear'),
  (_, PerfOverlayLevel.off) => strings.text('Stats hidden'),
  (_, PerfOverlayLevel.fps) => strings.frameUnit,
  (_, PerfOverlayLevel.detail) => strings.text('Full stats'),
  _ => formatPerfFieldValue(field, value, strings),
};

/// Choice [id] of [option] in the words of this page: one short segment each.
String formatGameConfigOption(
  EnhancementOption option,
  String id,
  AppStrings strings,
) {
  if (option.isToggle) return strings.switchState(on: id == 'on');
  if (id == 'auto') return strings.text('Auto');
  if (identical(option, makoOutput)) {
    return switch (id) {
      'off' => strings.switchState(on: false),
      'screen' => strings.text('Screen'),
      'x2' || 'x3' || 'x4' => formatEnhancementValue(option, id, strings),
      _ => id,
    };
  }
  if (identical(option, optiscalerUpscaler) && id == 'fsr31_12') {
    return '3.1 DX12';
  }
  if (identical(option, optiscalerQuality)) {
    return '${strings.isFrench ? id.replaceAll('.', ',') : id}×';
  }
  return formatEnhancementValue(option, id, strings);
}
