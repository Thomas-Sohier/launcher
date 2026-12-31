// Schema of the unified Game Configuration page, reused in both Global mode
// and Per-game override mode. Every row reads/writes through `PerfProfiles`.

import 'package:launcher_ui/launcher_ui.dart';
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
import 'package:switch_launcher/src/features/game_config/models/game_config_items.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_presentation.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

export 'package:switch_launcher/src/features/game_config/models/game_config_items.dart';
export 'package:switch_launcher/src/features/game_config/models/game_config_presentation.dart';

/// Ordered list of visible categories for the current scope and capabilities.
List<GameConfigCategory> buildGameConfigCategories({
  required bool includeResetAll,
  required bool includeControllerProfile,
}) => ValueList([
  GameConfigCategory.performance,
  GameConfigCategory.graphics,
  if (includeControllerProfile) GameConfigCategory.controller,
  if (includeResetAll) GameConfigCategory.summary,
]);

const _powerFields = <PerfField>[
  PerfField.performanceProfile,
  PerfField.tdpWatts,
  PerfField.autoTdpEnabled,
  PerfField.autoTdpMinWatts,
  PerfField.fpsLimit,
  PerfField.refreshRate,
];

const _processorFields = <PerfField>[
  PerfField.gpuClockMhz,
  PerfField.gpuClockMinMhz,
  PerfField.vramLimitMb,
  PerfField.cpuBoost,
  PerfField.smtEnabled,
];

const _performanceAdvancedFields = <PerfField>[
  PerfField.tdpBoostCapped,
  PerfField.tdpSpptWatts,
  PerfField.tdpFpptWatts,
  PerfField.thermalLimitC,
  PerfField.cpuMaxFreqMhz,
  PerfField.cpuCores,
  PerfField.cpuAffinityCores,
  PerfField.epp,
];

const _displayFields = <PerfField>[
  PerfField.renderScalePercent,
  PerfField.scalingFilter,
  PerfField.sharpness,
  PerfField.perfOverlayLevel,
];

const _displayAdvancedFields = <PerfField>[
  PerfField.displayScalePercent,
  PerfField.scalingMode,
  PerfField.allowTearing,
  PerfField.vrs,
];

/// Systems in the order they act on a picture, then FSR 4.
final _systemOrder = <Enhancement>[
  optiscaler,
  mako,
  for (final system in kEnhancements)
    if (system != optiscaler && system != mako) system,
];

GameConfigCategory _categoryForPerfField(PerfField field) => switch (field) {
  PerfField.performanceProfile ||
  PerfField.tdpWatts ||
  PerfField.tdpBoostCapped ||
  PerfField.tdpSpptWatts ||
  PerfField.tdpFpptWatts ||
  PerfField.thermalLimitC ||
  PerfField.autoTdpEnabled ||
  PerfField.autoTdpMinWatts ||
  PerfField.fpsLimit ||
  PerfField.refreshRate ||
  PerfField.gpuClockMhz ||
  PerfField.gpuClockMinMhz ||
  PerfField.vramLimitMb ||
  PerfField.cpuBoost ||
  PerfField.cpuMaxFreqMhz ||
  PerfField.smtEnabled ||
  PerfField.cpuAffinityCores ||
  PerfField.cpuCores ||
  PerfField.epp => GameConfigCategory.performance,
  PerfField.perfOverlayLevel ||
  PerfField.displayScalePercent ||
  PerfField.renderScalePercent ||
  PerfField.scalingMode ||
  PerfField.scalingFilter ||
  PerfField.sharpness ||
  PerfField.allowTearing ||
  PerfField.vrs => GameConfigCategory.graphics,
};

/// Ordered rows for a single [GameConfigCategory]: exactly what is drawn, in
/// that order.
///
/// [gpuManual] false hides the clock slider while the driver decides,
/// [vramManual] false hides the VRAM slider while Auto is active,
/// [autoTdpActive] false hides the Auto-TDP minimum power slider,
/// [sharpnessApplies] false the sharpness of a filter that has none.
/// [overrides] are the lines of the Summary table.
List<GameConfigItem> buildGameConfigCategoryItems(
  GameConfigCategory category, {
  required bool includeResetAll,
  EnhancementGaps missing = const {},
  EnhancementValues? enhancements,
  CatalogSourceKind? gameSource,
  ApplicationLaunchSpec? gameLaunchSpec,
  bool includeControllerProfile = false,
  bool includeGyroFallbackDetails = false,
  GyroMode? gyroMode,
  GyroFallbackCapabilities gyroCapabilities = const GyroFallbackCapabilities(),
  bool completeMode = true,
  bool autoTdpActive = false,
  bool gpuManual = true,
  bool gpuMinSupported = false,
  bool vramManual = false,
  bool sharpnessApplies = true,
  List<GameConfigOverrideEntry> overrides = const [],
}) {
  final isGlobal = !includeResetAll;
  GameConfigPerfItem perf(PerfField field, [String? section]) =>
      GameConfigPerfItem(
        field: field,
        section: section,
        description: gameConfigFieldDescription(field),
      );
  switch (category) {
    case GameConfigCategory.performance:
      return ValueList([
        for (final (i, field) in _powerFields.indexed)
          if (field != PerfField.autoTdpMinWatts || autoTdpActive)
            perf(field, i == 0 ? 'Power and pacing' : null),
        for (final field in _processorFields) ...[
          if (field == PerfField.gpuClockMhz)
            const GameConfigGpuManualItem(section: 'CPU and GPU')
          else if (field == PerfField.vramLimitMb)
            const GameConfigVramManualItem(),
          if (switch (field) {
            PerfField.gpuClockMhz => gpuManual,
            PerfField.gpuClockMinMhz => gpuManual && gpuMinSupported,
            PerfField.vramLimitMb => vramManual,
            _ => true,
          })
            perf(field),
        ],
        if (completeMode)
          for (final (i, field) in _performanceAdvancedFields.indexed)
            perf(field, i == 0 ? 'Advanced' : null),
      ]);

    case GameConfigCategory.graphics:
      final (:basic, :advanced) = _buildEnhancementItems(
        isGlobal: isGlobal,
        missing: missing,
        enhancements: enhancements,
        gameSource: gameSource,
        gameLaunchSpec: gameLaunchSpec,
        completeMode: completeMode,
      );
      return ValueList([
        ...basic,
        for (final (i, field) in _displayFields.indexed)
          if (field != PerfField.sharpness || sharpnessApplies)
            perf(field, i == 0 ? 'Gamescope and display' : null),
        const GameConfigHdrItem(),
        for (final (i, field) in _displayAdvancedFields.indexed)
          perf(field, i == 0 ? 'Scaling and presentation' : null),
        ...advanced,
      ]);

    case GameConfigCategory.controller:
      if (!includeControllerProfile) return ValueList(const []);
      final showFallback = gyroMode != null
          ? gyroMode != GyroMode.off
          : includeGyroFallbackDetails;
      return ValueList([
        const GameConfigControllerTargetItem(section: 'Virtual controller'),
        const GameConfigKeyboardNavItem(),
        if (gyroCapabilities.supportsActivation)
          const GameConfigGyroModeItem(section: 'Gyroscope')
        else
          const GameConfigGyroModeItem(
            section: 'Gyroscope',
            description:
                'Maps the gyroscope to mouse or right stick; stays active while this mode is selected',
          ),
        if (showFallback) ...const [
          GameConfigGyroActivationItem(),
          GameConfigGyroSensitivityItem(),
          GameConfigGyroInvertYItem(),
        ],
        for (final (i, paddle) in _paddleOrder.indexed)
          GameConfigPaddleItem(
            paddle: paddle,
            section: i == 0 ? 'Back paddles (Legion Go / Deck)' : null,
          ),
      ]);

    case GameConfigCategory.summary:
      if (!includeResetAll) return ValueList(const []);
      return ValueList([
        for (final entry in overrides) GameConfigOverrideItem(entry),
        const GameConfigResetAllItem(),
      ]);
  }
}

/// The two paddles of the mock-up (L4, R4), then the others.
final _paddleOrder = <String>[
  'LeftPaddle1',
  'RightPaddle1',
  for (final paddle in ControllerProfile.paddleButtons)
    if (paddle != 'LeftPaddle1' && paddle != 'RightPaddle1') paddle,
];

typedef _EnhancementRows = ({
  List<GameConfigItem> basic,
  List<GameConfigItem> advanced,
});

/// OptiScaler and MAKO lead the page; their other options and FSR 4 come after
/// the display rows.
_EnhancementRows _buildEnhancementItems({
  required bool isGlobal,
  required EnhancementGaps missing,
  required EnhancementValues? enhancements,
  required CatalogSourceKind? gameSource,
  required ApplicationLaunchSpec? gameLaunchSpec,
  required bool completeMode,
}) {
  final basic = <GameConfigItem>[];
  final advanced = <GameConfigItem>[];

  for (final system in _systemOrder) {
    final leading = _leadingOptions[system.id] ?? const <EnhancementOption>[];
    final heading = _systemHeadings[system.id] ?? system.name;
    if (missing[system.id] case final status?) {
      // In Per-game mode, hide missing enhancement systems completely.
      if (isGlobal) {
        (leading.isEmpty ? advanced : basic).add(
          GameConfigEnhancementStatusItem(
            system: system,
            status: status,
            section: heading,
          ),
        );
      }
      continue;
    }

    // In Per-game mode, follow the single-source-of-truth eligibility rules
    // on `CatalogSourceKind`.
    if (!isGlobal && gameSource != null) {
      if (!gameSource.supportsEnhancements(gameLaunchSpec)) continue;
      if (system.id == 'fsr4' && !gameSource.supportsFsr4(gameLaunchSpec)) {
        continue;
      }
    }

    final first = [
      for (final option in leading)
        // The multiplier only shows once MAKO is on.
        if (enhancements == null ||
            !identical(option, makoOutput) ||
            enhancements.applies(option))
          option,
    ];
    final others = [
      for (final option in system.options)
        if (!leading.contains(option) &&
            (isGlobal || !option.globalOnly) &&
            (completeMode || !option.advanced))
          option,
    ];
    for (final (i, option) in first.indexed) {
      basic.add(
        GameConfigEnhancementItem(
          option: option,
          section: i == 0 ? heading : null,
        ),
      );
    }
    for (final (i, option) in others.indexed) {
      advanced.add(
        GameConfigEnhancementItem(
          option: option,
          section: i > 0
              ? null
              : leading.isEmpty
              ? heading
              : _advancedHeadings[system.id],
        ),
      );
    }
  }
  return (basic: basic, advanced: advanced);
}

final _systemHeadings = <String, String>{
  optiscaler.id: 'OptiScaler (on launch)',
  mako.id: 'MAKO (frame generation)',
};

// Written out: a composed title would escape the check of the translations.
final _advancedHeadings = <String, String>{
  optiscaler.id: 'OptiScaler — Advanced',
  mako.id: 'MAKO — Advanced',
};

final _leadingOptions = <String, List<EnhancementOption>>{
  optiscaler.id: const [optiscalerUpscaler, optiscalerQuality],
  mako.id: const [makoLoad, makoOutput],
};

/// Active per-game overrides (perf + enhancements + controller/gyro) formatted
/// for the Summary category, next to what the global profile says.
List<GameConfigOverrideEntry> buildGameConfigOverrides({
  required GamePerfProfile? gameOverride,
  required ControllerProfile? controllerOverride,
  required AppStrings strings,
  GyroFallbackCapabilities gyroCapabilities = const GyroFallbackCapabilities(),
  GamePerfProfile globalPerf = GamePerfProfile.empty,
  ControllerProfile? globalController,
  GamepadTarget? globalTarget,
}) {
  final entries = <GameConfigOverrideEntry>[];
  void add(
    GameConfigCategory category,
    GameConfigItem target,
    IconData icon,
    String valueText,
    String globalText, {
    String? label,
  }) => entries.add(
    GameConfigOverrideEntry(
      category: category,
      label: strings.text(label ?? target.label),
      valueText: valueText,
      globalText: globalText,
      icon: icon,
      target: target,
    ),
  );

  if (gameOverride != null && gameOverride.enabled) {
    void fields(List<PerfField> order) {
      for (final field in order) {
        final value = gameOverride.valueOf(field);
        if (value == null) continue;
        add(
          _categoryForPerfField(field),
          GameConfigPerfItem(field: field),
          perfFieldIcon(field),
          formatGameConfigField(field, value, strings),
          formatGameConfigField(field, globalPerf.valueOf(field), strings),
          label: switch (field) {
            PerfField.fpsLimit => 'Frame limit',
            PerfField.refreshRate => 'Display refresh',
            PerfField.smtEnabled => 'SMT',
            PerfField.perfOverlayLevel => 'MangoHud stats',
            _ => null,
          },
        );
      }
    }

    fields(_powerFields);
    fields(_processorFields);
    fields(_performanceAdvancedFields);
    fields(_displayFields);
    fields(_displayAdvancedFields);

    final global = EnhancementValues(globalPerf.enhancements);
    for (final system in _systemOrder) {
      for (final option in system.options) {
        final raw = gameOverride.enhancements[option.key];
        if (raw == null) continue;
        add(
          GameConfigCategory.graphics,
          GameConfigEnhancementItem(option: option),
          option.icon,
          formatGameConfigOption(option, raw, strings),
          formatGameConfigOption(option, global[option], strings),
          // Out of its section, "Multiplier" says nothing.
          label: identical(option, makoOutput) ? option.label : null,
        );
      }
    }
  }

  if (controllerOverride != null) {
    const category = GameConfigCategory.controller;
    if (controllerOverride.targetGamepad case final target?) {
      add(
        category,
        const GameConfigControllerTargetItem(),
        LucideIcons.gamepad2,
        gamepadTargetLabel(target),
        gamepadTargetLabel(globalTarget ?? GamepadTarget.xb360),
        label: 'Virtual controller',
      );
    }

    if (controllerOverride.keyboardNav case final keyboardNav?) {
      String text({required bool on}) => strings.switchState(on: on);
      add(
        category,
        const GameConfigKeyboardNavItem(),
        LucideIcons.gamepad2,
        text(on: keyboardNav),
        text(on: globalController?.keyboardNav ?? false),
      );
    }

    if (controllerOverride.gyro case final gyro?) {
      final global = globalController?.gyro ?? GyroConfig.off;
      if (gyro.mode != global.mode) {
        add(
          category,
          const GameConfigGyroModeItem(),
          LucideIcons.compass,
          gameConfigGyroModeLabel(strings, gyro.mode),
          gameConfigGyroModeLabel(strings, global.mode),
        );
      }
      if (gyro.isFallback) {
        if (gyroCapabilities.supportsActivation &&
            gyro.activation != global.activation) {
          add(
            category,
            const GameConfigGyroActivationItem(),
            LucideIcons.touchpad,
            gameConfigGyroActivationLabel(strings, gyro.activation),
            gameConfigGyroActivationLabel(strings, global.activation),
            label: 'Gyro activation',
          );
        }
        if ((gyro.mode == GyroMode.asMouse ||
                gyroCapabilities.supportsStickSensitivity) &&
            gyro.sensitivityPercent != global.sensitivityPercent) {
          add(
            category,
            const GameConfigGyroSensitivityItem(),
            LucideIcons.slidersHorizontal,
            '${gyro.sensitivityPercent} %',
            '${global.sensitivityPercent} %',
            label: 'Gyro sensitivity',
          );
        }
        if (gyroCapabilities.supportsInvertY &&
            gyro.invertY != global.invertY) {
          String text({required bool on}) => strings.switchState(on: on);
          add(
            category,
            const GameConfigGyroInvertYItem(),
            LucideIcons.arrowUpDown,
            text(on: gyro.invertY),
            text(on: global.invertY),
          );
        }
      }
    }

    for (final paddle in _paddleOrder) {
      final mapped = controllerOverride.paddleMappings[paddle];
      if (mapped == null) continue;
      add(
        category,
        GameConfigPaddleItem(paddle: paddle),
        LucideIcons.gamepad2,
        mapped,
        globalController?.paddleMappings[paddle] ?? strings.text('None'),
      );
    }
  }

  return ValueList(entries);
}
