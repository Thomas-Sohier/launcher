// Schema of the unified Game Configuration page, reused in both Global mode
// and Per-game override mode. Every row reads/writes through `PerfProfiles`.

import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

export 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart'
    show formatEnhancementValue, formatPerfFieldValue;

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
    GameConfigCategory.performance => Icons.speed_rounded,
    GameConfigCategory.graphics => Icons.display_settings_rounded,
    GameConfigCategory.controller => Icons.sports_esports_rounded,
    GameConfigCategory.summary => Icons.checklist_rounded,
  };
}

/// Ordered list of visible categories for the current scope and capabilities.
List<GameConfigCategory> buildGameConfigCategories({
  required bool includeResetAll,
  required bool includeControllerProfile,
}) => List.unmodifiable([
  GameConfigCategory.performance,
  GameConfigCategory.graphics,
  if (includeControllerProfile) GameConfigCategory.controller,
  if (includeResetAll) GameConfigCategory.summary,
]);

/// What a row of the unified game configuration page edits or reports.
@immutable
sealed class GameConfigItem {
  const GameConfigItem({required this.label, this.section, this.description});

  final String label;

  /// Heading printed above this row when it starts a section.
  final String? section;
  final String? description;
}

final class GameConfigPerfItem extends GameConfigItem {
  GameConfigPerfItem({required this.field, super.section, super.description})
    : super(label: perfFieldLabel(field));

  final PerfField field;
}

final class GameConfigEnhancementItem extends GameConfigItem {
  GameConfigEnhancementItem({required this.option, super.section})
    : super(label: option.label, description: option.description);

  final EnhancementOption option;
}

/// Compact single-row status shown in Global mode when an enhancement system
/// is missing or not configured. Pressing A opens its install/setup help.
final class GameConfigEnhancementStatusItem extends GameConfigItem {
  GameConfigEnhancementStatusItem({
    required this.system,
    required this.status,
    super.section,
  }) : super(label: system.name, description: status.label);

  final Enhancement system;
  final EnhancementStatus status;
}

final class GameConfigResetAllItem extends GameConfigItem {
  const GameConfigResetAllItem()
    : super(
        label: 'Reset all to global',
        section: 'Reset',
        description: 'Clears every override saved for this game',
      );
}

/// Switches the virtual gamepad target (`xb360` / `ds5`) for the current
/// scope (Global or Per-game).
final class GameConfigControllerTargetItem extends GameConfigItem {
  const GameConfigControllerTargetItem({super.section})
    : super(
        label: 'Virtual controller',
        description:
            'DualSense enables native gyro and touchpad where supported',
      );
}

/// Remaps one back-paddle button (`LeftPaddle1/2`, `RightPaddle1/2/3`).
final class GameConfigPaddleItem extends GameConfigItem {
  const GameConfigPaddleItem({required this.paddle, super.section})
    : super(label: paddle);

  final String paddle;
}

/// Selects gyroscope mode (Inherit / Off / Native / Mouse / Right stick).
final class GameConfigGyroModeItem extends GameConfigItem {
  const GameConfigGyroModeItem({super.section, String? description})
    : super(
        label: 'Gyro mode',
        description:
            description ??
            'Maps the gyroscope to mouse or right stick in games without native support',
      );
}

/// Selects when gyro fallback mapping is active.
final class GameConfigGyroActivationItem extends GameConfigItem {
  const GameConfigGyroActivationItem() : super(label: 'Gyro activation');
}

/// Adjusts gyro fallback sensitivity percentage (50–200 %).
final class GameConfigGyroSensitivityItem extends GameConfigItem {
  const GameConfigGyroSensitivityItem() : super(label: 'Gyro sensitivity');
}

/// Inverts the vertical (Y) axis of gyro fallback mapping.
final class GameConfigGyroInvertYItem extends GameConfigItem {
  const GameConfigGyroInvertYItem() : super(label: 'Invert gyro Y axis');
}

/// Touch target for selecting a performance mode segment in `GameConfigPage`.
@immutable
class GameConfigSegmentTarget {
  const GameConfigSegmentTarget(this.profileId);

  final String profileId;

  @override
  bool operator ==(Object other) =>
      other is GameConfigSegmentTarget && other.profileId == profileId;

  @override
  int get hashCode => profileId.hashCode;
}

/// One active per-game override shown in the Summary category.
@immutable
class GameConfigOverrideEntry {
  const GameConfigOverrideEntry({
    required this.category,
    required this.label,
    required this.valueText,
    required this.icon,
  });

  final GameConfigCategory category;
  final String label;
  final String valueText;
  final IconData icon;

  @override
  bool operator ==(Object other) =>
      other is GameConfigOverrideEntry &&
      other.category == category &&
      other.label == label &&
      other.valueText == valueText &&
      other.icon == icon;

  @override
  int get hashCode => Object.hash(category, label, valueText, icon);
}

const _performanceCoreFields = <PerfField>[
  PerfField.performanceProfile,
  PerfField.tdpWatts,
  PerfField.fpsLimit,
  PerfField.refreshRate,
  PerfField.perfOverlayLevel,
];

const _performanceAdvancedFields = <PerfField>[
  PerfField.gpuClockMhz,
  PerfField.cpuBoost,
  PerfField.smtEnabled,
  PerfField.cpuCores,
  PerfField.cpuAffinityCores,
  PerfField.epp,
];

const _displayFields = <PerfField>[
  PerfField.displayScalePercent,
  PerfField.scalingMode,
  PerfField.scalingFilter,
  PerfField.sharpness,
  PerfField.allowTearing,
  PerfField.vrs,
];

String? _perfFieldDescription(PerfField field) => switch (field) {
  PerfField.performanceProfile =>
    'Hardware power profile requested while the game runs',
  PerfField.tdpWatts => 'Power limit in watts (custom profile)',
  PerfField.gpuClockMhz => 'Fixed GPU frequency in MHz, or Automatic',
  PerfField.cpuBoost => 'Enables or disables CPU turbo boost',
  PerfField.smtEnabled => 'Simultaneous multithreading (2 threads per core)',
  PerfField.cpuCores => 'Limits how many logical CPU cores stay online',
  PerfField.cpuAffinityCores =>
    'Physical cores assigned to the game process (no kernel hotplug)',
  PerfField.epp => 'Hints the CPU frequency governor (amd_pstate_epp)',
  PerfField.sharpness => 'Used by FSR and NIS scaling filters',
  PerfField.displayScalePercent =>
    'Toolkit UI scale (QT/GDK, 100–250 %) applied at launch; does not change Gamescope render resolution',
  PerfField.vrs => 'Variable rate shading',
  _ => null,
};

GameConfigCategory _categoryForPerfField(PerfField field) => switch (field) {
  PerfField.performanceProfile ||
  PerfField.tdpWatts ||
  PerfField.fpsLimit ||
  PerfField.refreshRate ||
  PerfField.perfOverlayLevel ||
  PerfField.gpuClockMhz ||
  PerfField.cpuBoost ||
  PerfField.smtEnabled ||
  PerfField.cpuAffinityCores ||
  PerfField.cpuCores ||
  PerfField.epp => GameConfigCategory.performance,
  PerfField.displayScalePercent ||
  PerfField.scalingMode ||
  PerfField.scalingFilter ||
  PerfField.sharpness ||
  PerfField.allowTearing ||
  PerfField.vrs => GameConfigCategory.graphics,
};

/// Ordered rows for a single [GameConfigCategory].
List<GameConfigItem> buildGameConfigCategoryItems(
  GameConfigCategory category, {
  required bool includeResetAll,
  EnhancementGaps missing = const {},
  CatalogSourceKind? gameSource,
  ApplicationLaunchSpec? gameLaunchSpec,
  bool includeControllerProfile = false,
  bool includeGyroFallbackDetails = false,
  GyroMode? gyroMode,
  GyroFallbackCapabilities gyroCapabilities = const GyroFallbackCapabilities(),
  bool completeMode = true,
}) {
  final isGlobal = !includeResetAll;
  switch (category) {
    case GameConfigCategory.performance:
      return List.unmodifiable([
        for (final (i, field) in _performanceCoreFields.indexed)
          GameConfigPerfItem(
            field: field,
            section: i == 0 ? 'Performance' : null,
            description: _perfFieldDescription(field),
          ),
        if (completeMode)
          for (final (i, field) in _performanceAdvancedFields.indexed)
            GameConfigPerfItem(
              field: field,
              section: i == 0 ? 'Advanced' : null,
              description: _perfFieldDescription(field),
            ),
      ]);

    case GameConfigCategory.graphics:
      final enhancementItems = _buildEnhancementItems(
        isGlobal: isGlobal,
        missing: missing,
        gameSource: gameSource,
        gameLaunchSpec: gameLaunchSpec,
        completeMode: completeMode,
      );
      return List.unmodifiable([
        for (final (i, field) in _displayFields.indexed)
          GameConfigPerfItem(
            field: field,
            section: i == 0 ? 'Display' : null,
            description: _perfFieldDescription(field),
          ),
        ...enhancementItems,
      ]);

    case GameConfigCategory.controller:
      if (!includeControllerProfile) return const [];
      final showFallback = gyroMode != null
          ? (gyroMode == GyroMode.asMouse || gyroMode == GyroMode.asRightStick)
          : includeGyroFallbackDetails;
      final showSensitivity =
          gyroMode == GyroMode.asMouse ||
          gyroCapabilities.supportsStickSensitivity;
      return List.unmodifiable([
        const GameConfigControllerTargetItem(section: 'Controller'),
        if (gyroCapabilities.supportsActivation)
          const GameConfigGyroModeItem()
        else
          const GameConfigGyroModeItem(
            description:
                'Maps the gyroscope to mouse or right stick; stays active while this mode is selected',
          ),
        if (showFallback) ...[
          if (gyroCapabilities.supportsActivation)
            const GameConfigGyroActivationItem(),
          if (showSensitivity) const GameConfigGyroSensitivityItem(),
          if (gyroCapabilities.supportsInvertY)
            const GameConfigGyroInvertYItem(),
        ],
        for (final (i, paddle) in ControllerProfile.paddleButtons.indexed)
          GameConfigPaddleItem(
            paddle: paddle,
            section: i == 0 ? 'Back paddles' : null,
          ),
      ]);

    case GameConfigCategory.summary:
      if (!includeResetAll) return const [];
      return const [GameConfigResetAllItem()];
  }
}

List<GameConfigItem> _buildEnhancementItems({
  required bool isGlobal,
  required EnhancementGaps missing,
  required CatalogSourceKind? gameSource,
  ApplicationLaunchSpec? gameLaunchSpec,
  required bool completeMode,
}) {
  final enhancementItems = <GameConfigItem>[];

  for (final system in kEnhancements) {
    if (missing[system.id] case final status?) {
      if (isGlobal) {
        enhancementItems.add(
          GameConfigEnhancementStatusItem(
            system: system,
            status: status,
            section: system.name,
          ),
        );
      }
      // In Per-game mode, hide missing enhancement systems completely.
      continue;
    }

    // In Per-game mode, follow the single-source-of-truth eligibility rules
    // on `CatalogSourceKind`.
    if (!isGlobal && gameSource != null) {
      if (!gameSource.supportsEnhancements(gameLaunchSpec)) {
        continue;
      }
      if (system.id == 'fsr4' && !gameSource.supportsFsr4(gameLaunchSpec)) {
        continue;
      }
    }

    final options = [
      for (final option in system.options)
        if ((isGlobal || !option.globalOnly) &&
            (completeMode || !option.advanced))
          option,
    ];
    if (options.isEmpty) continue;

    final basic = [
      for (final o in options)
        if (!o.advanced) o,
    ];
    final advanced = [
      for (final o in options)
        if (o.advanced) o,
    ];

    for (final (optIndex, option) in basic.indexed) {
      enhancementItems.add(
        GameConfigEnhancementItem(
          option: option,
          section: optIndex == 0 ? system.name : null,
        ),
      );
    }
    for (final (optIndex, option) in advanced.indexed) {
      enhancementItems.add(
        GameConfigEnhancementItem(
          option: option,
          section: optIndex == 0
              ? (basic.isEmpty ? system.name : '${system.name} — Advanced')
              : null,
        ),
      );
    }
  }

  return enhancementItems;
}

/// Ordered rows across all visible categories of the Game Configuration page.
/// [includeResetAll] is true in Per-game mode only.
List<GameConfigItem> buildGameConfigItems({
  required bool includeResetAll,
  EnhancementGaps missing = const {},
  CatalogSourceKind? gameSource,
  ApplicationLaunchSpec? gameLaunchSpec,
  bool includeControllerProfile = false,
  bool includeGyroFallbackDetails = false,
  GyroMode? gyroMode,
  GyroFallbackCapabilities gyroCapabilities = const GyroFallbackCapabilities(),
  bool completeMode = true,
}) => List.unmodifiable([
  for (final category in buildGameConfigCategories(
    includeResetAll: includeResetAll,
    includeControllerProfile: includeControllerProfile,
  ))
    ...buildGameConfigCategoryItems(
      category,
      includeResetAll: includeResetAll,
      missing: missing,
      gameSource: gameSource,
      gameLaunchSpec: gameLaunchSpec,
      includeControllerProfile: includeControllerProfile,
      includeGyroFallbackDetails: includeGyroFallbackDetails,
      gyroMode: gyroMode,
      gyroCapabilities: gyroCapabilities,
      completeMode: completeMode,
    ),
]);

/// Discreet warnings for conflicting upscalers or frame generators.
List<String> gameConfigGraphicsWarnings({
  required GamePerfProfile effectiveProfile,
  required EnhancementValues effectiveEnhancements,
  required EnhancementGaps missing,
}) {
  final warnings = <String>[];
  final optiAvailable = !missing.containsKey(optiscaler.id);
  final makoAvailable = !missing.containsKey(mako.id);

  if (optiAvailable &&
      effectiveProfile.scalingFilter == ScalingFilter.fsr &&
      (effectiveEnhancements[optiscalerUpscaler] != 'auto' ||
          effectiveEnhancements[optiscalerQuality] != 'auto')) {
    warnings.add(
      'Gamescope FSR is active with OptiScaler. Set Image to Smooth to avoid stacking two upscalers.',
    );
  }

  final makoFgActive =
      makoAvailable &&
      effectiveEnhancements.isOn(makoLoad) &&
      effectiveEnhancements[makoOutput] != 'off';
  final optiFg = effectiveEnhancements[optiscalerFrameGen];
  final optiFgActive =
      optiAvailable && (optiFg == 'optifg' || optiFg == 'nukems');
  if (makoFgActive && optiFgActive) {
    warnings.add(
      'MAKO and OptiScaler frame generation are both active. Disable one to avoid double frame generation.',
    );
  }

  return warnings;
}

/// Active per-game overrides (perf + enhancements + controller/gyro) formatted
/// for the Summary category.
List<GameConfigOverrideEntry> buildGameConfigOverrides({
  required GamePerfProfile? gameOverride,
  required ControllerProfile? controllerOverride,
  required AppStrings strings,
  GyroFallbackCapabilities gyroCapabilities = const GyroFallbackCapabilities(),
}) {
  final entries = <GameConfigOverrideEntry>[];

  if (gameOverride != null && gameOverride.enabled) {
    const perfOrder = <PerfField>[
      ..._performanceCoreFields,
      ..._performanceAdvancedFields,
      ..._displayFields,
    ];
    for (final field in perfOrder) {
      final value = gameOverride.valueOf(field);
      if (value == null) continue;
      entries.add(
        GameConfigOverrideEntry(
          category: _categoryForPerfField(field),
          label: strings.text(perfFieldLabel(field)),
          valueText: formatPerfFieldValue(field, value, strings),
          icon: perfFieldIcon(field),
        ),
      );
    }

    for (final system in kEnhancements) {
      for (final option in system.options) {
        final raw = gameOverride.enhancements[option.key];
        if (raw == null) continue;
        entries.add(
          GameConfigOverrideEntry(
            category: GameConfigCategory.graphics,
            label: strings.text(option.label),
            valueText: formatEnhancementValue(option, raw, strings),
            icon: option.icon,
          ),
        );
      }
    }
  }

  if (controllerOverride != null) {
    if (controllerOverride.targetGamepad case final target?) {
      entries.add(
        GameConfigOverrideEntry(
          category: GameConfigCategory.controller,
          label: strings.text('Virtual controller'),
          valueText: switch (target) {
            GamepadTarget.xb360 => 'Xbox 360',
            GamepadTarget.ds5 => 'DualSense',
          },
          icon: Icons.sports_esports_rounded,
        ),
      );
    }

    if (controllerOverride.gyro case final gyro?) {
      entries.add(
        GameConfigOverrideEntry(
          category: GameConfigCategory.controller,
          label: strings.text('Gyro mode'),
          valueText: gyroModeLabel(strings, gyro.mode),
          icon: Icons.screen_rotation_rounded,
        ),
      );
      if (gyro.isFallback) {
        if (gyroCapabilities.supportsActivation) {
          entries.add(
            GameConfigOverrideEntry(
              category: GameConfigCategory.controller,
              label: strings.text('Gyro activation'),
              valueText: gyroActivationLabel(strings, gyro.activation),
              icon: Icons.touch_app_rounded,
            ),
          );
        }
        if (gyro.mode == GyroMode.asMouse ||
            gyroCapabilities.supportsStickSensitivity) {
          entries.add(
            GameConfigOverrideEntry(
              category: GameConfigCategory.controller,
              label: strings.text('Gyro sensitivity'),
              valueText: '${gyro.sensitivityPercent} %',
              icon: Icons.tune_rounded,
            ),
          );
        }
        if (gyroCapabilities.supportsInvertY && gyro.invertY) {
          entries.add(
            GameConfigOverrideEntry(
              category: GameConfigCategory.controller,
              label: strings.text('Invert gyro Y axis'),
              valueText: strings.text('On'),
              icon: Icons.swap_vert_rounded,
            ),
          );
        }
      }
    }

    for (final paddle in ControllerProfile.paddleButtons) {
      final mapped = controllerOverride.paddleMappings[paddle];
      if (mapped == null) continue;
      entries.add(
        GameConfigOverrideEntry(
          category: GameConfigCategory.controller,
          label: strings.text(paddle),
          valueText: mapped,
          icon: Icons.gamepad_rounded,
        ),
      );
    }
  }

  return List.unmodifiable(entries);
}

/// Offered choices for a [PerfField]. `null` means Automatic / default.
List<Object?> perfFieldChoices(
  PerfField field, {
  required int physicalCores,
  bool isGlobal = false,
  QuickSettings? hardware,
}) {
  switch (field) {
    case PerfField.performanceProfile:
      final reported = hardware?.profiles ?? const <String>[];
      if (reported.isNotEmpty) {
        return [null, ...reported];
      }
      return const [null, 'low-power', 'balanced', 'performance', 'custom'];
    case PerfField.tdpWatts:
      final tdp = hardware?.tdp;
      final min = tdp?.min ?? 5;
      final max = tdp?.max ?? 40;
      return [null, for (var w = min; w <= max; w++) w];
    case PerfField.gpuClockMhz:
      final gpu = hardware?.gpuClock;
      final min = gpu?.min ?? 800;
      final max = gpu?.effectiveMax ?? 2700;
      final list = <Object?>[null];
      for (var mhz = min; mhz <= max; mhz += GpuClockRange.step) {
        list.add(mhz);
      }
      if (list.last != max) list.add(max);
      return list;
    case PerfField.cpuBoost:
    case PerfField.smtEnabled:
    case PerfField.allowTearing:
      return const [null, true, false];
    case PerfField.cpuAffinityCores:
      final limit = physicalCores > 0 ? physicalCores : 16;
      return [
        // Global mode uses null for automatic/all cores; Per-game mode uses 0
        // to explicitly override a limited global setting back to all cores.
        if (isGlobal) null else 0,
        for (var c = 1; c <= limit; c++) c,
      ];
    case PerfField.fpsLimit:
      return const [null, 0, 30, 40, 45, 48, 60, 72, 90, 120, 144];
    case PerfField.refreshRate:
      return const [null, 0, 60, 90, 120, 144];
    case PerfField.scalingMode:
      return const [null, ...ScalingMode.values];
    case PerfField.scalingFilter:
      return const [null, ...ScalingFilter.values];
    case PerfField.sharpness:
      return [null, for (var s = 0; s <= DisplayPerfPort.maxSharpness; s++) s];
    case PerfField.displayScalePercent:
      return const [null, 100, 125, 150, 175, 200, 225, 250];
    case PerfField.vrs:
      return const [null, ...VrsMode.values];
    case PerfField.perfOverlayLevel:
      return const [null, ...PerfOverlayLevel.values];
    case PerfField.cpuCores:
      final cores = hardware?.cpuCores;
      final min = cores?.min ?? 1;
      final max = cores?.max ?? (physicalCores > 0 ? physicalCores * 2 : 16);
      return [null, for (var c = min; c <= max; c++) c];
    case PerfField.epp:
      return const [
        null,
        'default',
        'performance',
        'balance_performance',
        'balance_power',
        'power',
      ];
  }
}

/// Whether [item] currently has an effect given the effective profile values
/// and enhancement gaps/obstacles.
bool isGameConfigItemEnabled({
  required GameConfigItem item,
  required GamePerfProfile effectiveProfile,
  required EnhancementValues effectiveEnhancements,
  required EnhancementGaps missing,
  required Map<String, String> obstacles,
  required bool hasOverrides,
  bool isSteamGame = false,
}) => switch (item) {
  GameConfigPerfItem(:final field) => switch (field) {
    PerfField.tdpWatts => effectiveProfile.performanceProfile == customProfile,
    PerfField.cpuAffinityCores => !isSteamGame,
    PerfField.sharpness =>
      effectiveProfile.scalingFilter == ScalingFilter.fsr ||
          effectiveProfile.scalingFilter == ScalingFilter.nis,
    _ => true,
  },
  GameConfigEnhancementItem(:final option) =>
    effectiveEnhancements.applies(option) &&
        !option.isMissing(missing) &&
        !obstacles.containsKey(option.key),
  GameConfigEnhancementStatusItem() => true,
  GameConfigControllerTargetItem() => true,
  GameConfigGyroModeItem() => true,
  GameConfigGyroActivationItem() => true,
  GameConfigGyroSensitivityItem() => true,
  GameConfigGyroInvertYItem() => true,
  GameConfigPaddleItem() => true,
  GameConfigResetAllItem() => hasOverrides,
};
