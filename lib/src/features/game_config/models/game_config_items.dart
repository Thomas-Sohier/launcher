// Categories and row item types for the unified Game Configuration page.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_presentation.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';

/// Categories shown in the two-column Game Configuration sidebar.
enum GameConfigCategory {
  performance,
  graphics,
  controller,
  summary;

  String get label => switch (this) {
    GameConfigCategory.performance => 'Performance',
    GameConfigCategory.graphics => 'Display & Graphics',
    GameConfigCategory.controller => 'Controller & Gyro',
    GameConfigCategory.summary => 'Summary',
  };

  IconData get icon => switch (this) {
    GameConfigCategory.performance => LucideIcons.gauge,
    GameConfigCategory.graphics => LucideIcons.monitorCog,
    GameConfigCategory.controller => LucideIcons.gamepad2,
    GameConfigCategory.summary => LucideIcons.squareCheckBig,
  };

  /// Name of the tab when the page is embedded in Settings.
  String get shortLabel => switch (this) {
    GameConfigCategory.performance => 'Performance',
    GameConfigCategory.graphics => 'Graphics',
    GameConfigCategory.controller => 'Controller',
    GameConfigCategory.summary => 'Summary',
  };
}

/// What a row of the unified game configuration page edits or reports.
@immutable
sealed class GameConfigItem {
  const GameConfigItem({required this.label, this.section, this.description});

  final String label;

  /// Heading printed above this row when it starts a section.
  final String? section;
  final String? description;

  /// Identity of the row, stable while the list around it changes.
  String get id;

  /// Drawn as a switch: A flips it.
  bool get isToggle => switch (this) {
    GameConfigPerfItem(:final field) => togglePerfFields.contains(field),
    GameConfigEnhancementItem(:final option) => option.isToggle,
    GameConfigGpuManualItem() ||
    GameConfigVramManualItem() ||
    GameConfigHdrItem() ||
    GameConfigKeyboardNavItem() ||
    GameConfigGyroInvertYItem() => true,
    _ => false,
  };

  /// Drawn as a slider: only ←/→ and the finger move it.
  bool get isSlider => switch (this) {
    GameConfigPerfItem(:final field) =>
      field == PerfField.tdpWatts ||
          field == PerfField.tdpSpptWatts ||
          field == PerfField.tdpFpptWatts ||
          field == PerfField.thermalLimitC ||
          field == PerfField.autoTdpMinWatts ||
          field == PerfField.gpuClockMhz ||
          field == PerfField.gpuClockMinMhz ||
          field == PerfField.cpuMaxFreqMhz ||
          field == PerfField.vramLimitMb ||
          field == PerfField.sharpness,
    GameConfigGyroSensitivityItem() => true,
    _ => false,
  };
}

@immutable
final class GameConfigPerfItem extends GameConfigItem {
  GameConfigPerfItem({required this.field, super.section, super.description})
    : super(label: gameConfigFieldLabel(field));

  final PerfField field;

  @override
  String get id => 'perf.${field.name}';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigPerfItem &&
          other.field == field &&
          other.section == section &&
          other.description == description;

  @override
  int get hashCode => Object.hash(runtimeType, field, section, description);
}

@immutable
final class GameConfigEnhancementItem extends GameConfigItem {
  GameConfigEnhancementItem({required this.option, super.section})
    : super(
        label: gameConfigOptionLabel(option),
        description: gameConfigOptionDescription(option),
      );

  final EnhancementOption option;

  @override
  String get id => 'option.${option.key}';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigEnhancementItem &&
          other.option == option &&
          other.section == section;

  @override
  int get hashCode => Object.hash(runtimeType, option, section);
}

/// Compact single-row status shown in Global mode when an enhancement system
/// is missing or not configured. Pressing A opens its install/setup help.
@immutable
final class GameConfigEnhancementStatusItem extends GameConfigItem {
  GameConfigEnhancementStatusItem({
    required this.system,
    required this.status,
    super.section,
  }) : super(label: system.name, description: status.label);

  final Enhancement system;
  final EnhancementStatus status;

  @override
  String get id => 'system.${system.id}';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigEnhancementStatusItem &&
          other.system == system &&
          other.status == status &&
          other.section == section;

  @override
  int get hashCode => Object.hash(runtimeType, system, status, section);
}

/// Fixed or automatic GPU clock: the same value as the
/// [PerfField.gpuClockMhz] row, null while the driver decides.
@immutable
final class GameConfigGpuManualItem extends GameConfigItem {
  const GameConfigGpuManualItem({super.section})
    : super(
        label: 'Manual GPU clock',
        description: 'Locks the GPU clock to avoid fluctuations',
      );

  @override
  String get id => 'gpuManual';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigGpuManualItem && other.section == section;

  @override
  int get hashCode => Object.hash(runtimeType, section);
}

/// Custom or automatic VRAM budget cap: controls [PerfField.vramLimitMb].
@immutable
final class GameConfigVramManualItem extends GameConfigItem {
  const GameConfigVramManualItem({super.section})
    : super(
        label: 'Custom VRAM limit',
        description: 'Caps the VRAM budget reported to games at launch',
      );

  @override
  String get id => 'vramManual';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigVramManualItem && other.section == section;

  @override
  int get hashCode => Object.hash(runtimeType, section);
}

/// HDR of the session: one switch for the whole machine, so a game cannot
/// override it.
@immutable
final class GameConfigHdrItem extends GameConfigItem {
  const GameConfigHdrItem({super.section}) : super(label: 'HDR');

  @override
  String get id => 'hdr';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigHdrItem && other.section == section;

  @override
  int get hashCode => Object.hash(runtimeType, section);
}

/// One line of the Summary table: an override and its way back.
@immutable
final class GameConfigOverrideItem extends GameConfigItem {
  GameConfigOverrideItem(this.entry) : super(label: entry.label);

  final GameConfigOverrideEntry entry;

  @override
  String get id => 'override.${entry.target.id}';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigOverrideItem && other.entry == entry;

  @override
  int get hashCode => Object.hash(runtimeType, entry);
}

@immutable
final class GameConfigResetAllItem extends GameConfigItem {
  const GameConfigResetAllItem()
    : super(
        label: 'Reset all to global profile',
        section: 'Reset overrides',
        description: 'Clears every override saved for this game',
      );

  @override
  String get id => 'resetAll';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GameConfigResetAllItem;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Switches the virtual gamepad target (`xb360` / `ds5`) for the current
/// scope (Global or Per-game).
@immutable
final class GameConfigControllerTargetItem extends GameConfigItem {
  const GameConfigControllerTargetItem({super.section})
    : super(
        label: 'Type exposed to the game',
        description:
            'DualSense enables native gyro and touchpad in compatible games.',
      );

  @override
  String get id => 'controller.target';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigControllerTargetItem && other.section == section;

  @override
  int get hashCode => Object.hash(runtimeType, section);
}

/// Maps D-pad / left stick to arrow keys, A to Enter and B to Escape.
@immutable
final class GameConfigKeyboardNavItem extends GameConfigItem {
  const GameConfigKeyboardNavItem({super.section})
    : super(
        label: 'Keyboard navigation',
        description:
            'Maps D-pad and left stick to arrow keys, A to Enter and B to Escape',
      );

  @override
  String get id => 'controller.keyboardNav';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigKeyboardNavItem && other.section == section;

  @override
  int get hashCode => Object.hash(runtimeType, section);
}

/// Remaps one back-paddle button (`LeftPaddle1/2`, `RightPaddle1/2/3`).
@immutable
final class GameConfigPaddleItem extends GameConfigItem {
  GameConfigPaddleItem({required this.paddle, super.section})
    : super(label: gameConfigPaddleLabel(paddle));

  final String paddle;

  @override
  String get id => 'paddle.$paddle';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigPaddleItem &&
          other.paddle == paddle &&
          other.section == section;

  @override
  int get hashCode => Object.hash(runtimeType, paddle, section);
}

/// Selects gyroscope mode (Inherit / Off / Native / Mouse / Right stick).
@immutable
final class GameConfigGyroModeItem extends GameConfigItem {
  const GameConfigGyroModeItem({super.section, String? description})
    : super(
        label: 'Gyro mode',
        description:
            description ??
            'Maps the gyroscope to mouse or right stick in games without native support',
      );

  @override
  String get id => 'gyro.mode';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigGyroModeItem &&
          other.section == section &&
          other.description == description;

  @override
  int get hashCode => Object.hash(runtimeType, section, description);
}

/// Selects when gyro fallback mapping is active.
@immutable
final class GameConfigGyroActivationItem extends GameConfigItem {
  const GameConfigGyroActivationItem() : super(label: 'Activation');

  @override
  String get id => 'gyro.activation';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GameConfigGyroActivationItem;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Adjusts gyro fallback sensitivity percentage (50–200 %).
@immutable
final class GameConfigGyroSensitivityItem extends GameConfigItem {
  const GameConfigGyroSensitivityItem() : super(label: 'Sensitivity');

  @override
  String get id => 'gyro.sensitivity';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GameConfigGyroSensitivityItem;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Inverts the vertical (Y) axis of gyro fallback mapping.
@immutable
final class GameConfigGyroInvertYItem extends GameConfigItem {
  const GameConfigGyroInvertYItem() : super(label: 'Invert gyro Y axis');

  @override
  String get id => 'gyro.invertY';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is GameConfigGyroInvertYItem;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// One active per-game override shown in the Summary category.
@immutable
class GameConfigOverrideEntry {
  const GameConfigOverrideEntry({
    required this.category,
    required this.label,
    required this.valueText,
    required this.icon,
    required this.target,
    this.globalText = '',
  });

  final GameConfigCategory category;
  final String label;
  final String valueText;
  final IconData icon;

  /// The row that edits this value: resetting the entry resets it.
  final GameConfigItem target;

  /// What the game gets back once the override is gone.
  final String globalText;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GameConfigOverrideEntry &&
          other.category == category &&
          other.label == label &&
          other.valueText == valueText &&
          other.icon == icon &&
          other.target == target &&
          other.globalText == globalText;

  @override
  int get hashCode =>
      Object.hash(category, label, valueText, icon, target, globalText);
}
