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
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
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

/// Name of [field] on this page. The quick menu has its own, shorter ones.
String gameConfigFieldLabel(PerfField field) => switch (field) {
  PerfField.performanceProfile => 'Power mode',
  PerfField.refreshRate => 'Screen refresh',
  PerfField.cpuBoost => 'CPU turbo boost',
  PerfField.smtEnabled => 'SMT (multithreading)',
  PerfField.scalingFilter => 'Image filter',
  PerfField.perfOverlayLevel => 'Stats (MangoHud)',
  PerfField.vrs => 'Variable rate shading',
  _ => perfFieldLabel(field),
};

/// Name of [option] on this page.
String gameConfigOptionLabel(EnhancementOption option) => switch (option) {
  optiscalerUpscaler => 'Upscaling engine',
  optiscalerQuality => 'Resolution ratio',
  makoLoad => 'Enable MAKO',
  makoOutput => 'Multiplier',
  _ => option.label,
};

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

  /// Identity of the row, stable while the list around it changes.
  String get id;

  /// Drawn as a switch: A flips it.
  bool get isToggle => switch (this) {
    GameConfigPerfItem(:final field) =>
      field == PerfField.cpuBoost ||
          field == PerfField.smtEnabled ||
          field == PerfField.allowTearing,
    GameConfigEnhancementItem(:final option) => option.isToggle,
    GameConfigGpuManualItem() ||
    GameConfigHdrItem() ||
    GameConfigGyroInvertYItem() => true,
    _ => false,
  };

  /// Drawn as a slider: only ←/→ and the finger move it.
  bool get isSlider => switch (this) {
    GameConfigPerfItem(:final field) =>
      field == PerfField.tdpWatts ||
          field == PerfField.gpuClockMhz ||
          field == PerfField.sharpness,
    GameConfigGyroSensitivityItem() => true,
    _ => false,
  };
}

/// The help bubble of [item] (+); null when its line says it all.
HelpBubbleState? gameConfigItemHelp(
  GameConfigItem item,
  EnhancementGaps missing,
) => switch (item) {
  GameConfigPerfItem(:final field) => perfFieldHelp(field),
  GameConfigGpuManualItem() => perfFieldHelp(PerfField.gpuClockMhz),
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

final class GameConfigPerfItem extends GameConfigItem {
  GameConfigPerfItem({required this.field, super.section, super.description})
    : super(label: gameConfigFieldLabel(field));

  final PerfField field;

  @override
  String get id => 'perf.${field.name}';
}

final class GameConfigEnhancementItem extends GameConfigItem {
  GameConfigEnhancementItem({required this.option, super.section})
    : super(
        label: gameConfigOptionLabel(option),
        description: identical(option, makoLoad)
            ? 'Frame generation controlled live from the quick menu'
            : option.description,
      );

  final EnhancementOption option;

  @override
  String get id => 'option.${option.key}';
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

  @override
  String get id => 'system.${system.id}';
}

/// Fixed or automatic GPU clock: the same value as the
/// [PerfField.gpuClockMhz] row, null while the driver decides.
final class GameConfigGpuManualItem extends GameConfigItem {
  const GameConfigGpuManualItem({super.section})
    : super(
        label: 'Manual GPU clock',
        description: 'Locks the GPU clock to avoid fluctuations',
      );

  @override
  String get id => 'gpuManual';
}

/// HDR of the session: one switch for the whole machine, so a game cannot
/// override it.
final class GameConfigHdrItem extends GameConfigItem {
  const GameConfigHdrItem({super.section}) : super(label: 'HDR');

  @override
  String get id => 'hdr';
}

/// Settings of the mock-ups nothing on the system can carry out: shown dimmed
/// with the reason, never stored nor counted.
enum GameConfigUnavailable {
  vibrance('Colour vibrance'),
  stickDeadzone('Stick deadzone');

  const GameConfigUnavailable(this.label);

  final String label;
}

final class GameConfigUnavailableItem extends GameConfigItem {
  GameConfigUnavailableItem(this.setting, {super.section})
    : super(label: setting.label);

  final GameConfigUnavailable setting;

  @override
  String get id => 'unavailable.${setting.name}';
}

/// One line of the Summary table: an override and its way back.
final class GameConfigOverrideItem extends GameConfigItem {
  GameConfigOverrideItem(this.entry) : super(label: entry.label);

  final GameConfigOverrideEntry entry;

  @override
  String get id => 'override.${entry.target.id}';
}

final class GameConfigResetAllItem extends GameConfigItem {
  const GameConfigResetAllItem()
    : super(
        label: 'Reset all to global profile',
        section: 'Reset overrides',
        description: 'Clears every override saved for this game',
      );

  @override
  String get id => 'resetAll';
}

/// Switches the virtual gamepad target (`xb360` / `ds5`) for the current
/// scope (Global or Per-game).
final class GameConfigControllerTargetItem extends GameConfigItem {
  const GameConfigControllerTargetItem({super.section})
    : super(
        label: 'Type exposed to the game',
        description:
            'DualSense enables native gyro and touchpad in compatible games.',
      );

  @override
  String get id => 'controller.target';
}

/// Remaps one back-paddle button (`LeftPaddle1/2`, `RightPaddle1/2/3`).
final class GameConfigPaddleItem extends GameConfigItem {
  GameConfigPaddleItem({required this.paddle, super.section})
    : super(label: _paddleLabels[paddle] ?? paddle);

  final String paddle;

  @override
  String get id => 'paddle.$paddle';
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

  @override
  String get id => 'gyro.mode';
}

/// Selects when gyro fallback mapping is active.
final class GameConfigGyroActivationItem extends GameConfigItem {
  const GameConfigGyroActivationItem() : super(label: 'Activation');

  @override
  String get id => 'gyro.activation';
}

/// Adjusts gyro fallback sensitivity percentage (50–200 %).
final class GameConfigGyroSensitivityItem extends GameConfigItem {
  const GameConfigGyroSensitivityItem() : super(label: 'Sensitivity');

  @override
  String get id => 'gyro.sensitivity';
}

/// Inverts the vertical (Y) axis of gyro fallback mapping.
final class GameConfigGyroInvertYItem extends GameConfigItem {
  const GameConfigGyroInvertYItem() : super(label: 'Invert gyro Y axis');

  @override
  String get id => 'gyro.invertY';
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
      other is GameConfigOverrideEntry &&
      other.category == category &&
      other.label == label &&
      other.valueText == valueText &&
      other.icon == icon &&
      other.target.id == target.id &&
      other.globalText == globalText;

  @override
  int get hashCode =>
      Object.hash(category, label, valueText, icon, target.id, globalText);
}

const _powerFields = <PerfField>[
  PerfField.performanceProfile,
  PerfField.tdpWatts,
  PerfField.fpsLimit,
  PerfField.refreshRate,
];

const _processorFields = <PerfField>[
  PerfField.gpuClockMhz,
  PerfField.cpuBoost,
  PerfField.smtEnabled,
];

const _performanceAdvancedFields = <PerfField>[
  PerfField.cpuCores,
  PerfField.cpuAffinityCores,
  PerfField.epp,
];

const _displayFields = <PerfField>[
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

String? _perfFieldDescription(PerfField field) => switch (field) {
  PerfField.cpuBoost => 'Turning it off saves battery in light games',
  PerfField.smtEnabled => 'Worth turning off for some emulators',
  PerfField.cpuCores => 'Limits how many logical CPU cores stay online',
  PerfField.cpuAffinityCores =>
    'Physical cores assigned to the game process (no kernel hotplug)',
  PerfField.epp => 'Hints the CPU frequency governor (amd_pstate_epp)',
  PerfField.sharpness => 'Used by FSR and NIS scaling filters',
  PerfField.displayScalePercent =>
    'Toolkit UI scale (QT/GDK, 100–250 %) applied at launch; does not change Gamescope render resolution',
  _ => null,
};

GameConfigCategory _categoryForPerfField(PerfField field) => switch (field) {
  PerfField.performanceProfile ||
  PerfField.tdpWatts ||
  PerfField.fpsLimit ||
  PerfField.refreshRate ||
  PerfField.gpuClockMhz ||
  PerfField.cpuBoost ||
  PerfField.smtEnabled ||
  PerfField.cpuAffinityCores ||
  PerfField.cpuCores ||
  PerfField.epp => GameConfigCategory.performance,
  PerfField.perfOverlayLevel ||
  PerfField.displayScalePercent ||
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
  bool gpuManual = true,
  bool sharpnessApplies = true,
  List<GameConfigOverrideEntry> overrides = const [],
}) {
  final isGlobal = !includeResetAll;
  GameConfigPerfItem perf(PerfField field, [String? section]) =>
      GameConfigPerfItem(
        field: field,
        section: section,
        description: _perfFieldDescription(field),
      );
  switch (category) {
    case GameConfigCategory.performance:
      return List.unmodifiable([
        for (final (i, field) in _powerFields.indexed)
          perf(field, i == 0 ? 'Power and pacing' : null),
        const GameConfigGpuManualItem(section: 'CPU and GPU'),
        for (final field in _processorFields)
          if (field != PerfField.gpuClockMhz || gpuManual) perf(field),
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
      return List.unmodifiable([
        ...basic,
        for (final (i, field) in _displayFields.indexed)
          if (field != PerfField.sharpness || sharpnessApplies)
            perf(field, i == 0 ? 'Gamescope and display' : null),
        const GameConfigHdrItem(),
        GameConfigUnavailableItem(GameConfigUnavailable.vibrance),
        for (final (i, field) in _displayAdvancedFields.indexed)
          perf(field, i == 0 ? 'Scaling and presentation' : null),
        ...advanced,
      ]);

    case GameConfigCategory.controller:
      if (!includeControllerProfile) return const [];
      final showFallback = gyroMode != null
          ? gyroMode != GyroMode.off
          : includeGyroFallbackDetails;
      return List.unmodifiable([
        const GameConfigControllerTargetItem(section: 'Virtual controller'),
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
        GameConfigUnavailableItem(
          GameConfigUnavailable.stickDeadzone,
          section: 'Sticks',
        ),
      ]);

    case GameConfigCategory.summary:
      if (!includeResetAll) return const [];
      return List.unmodifiable([
        for (final entry in overrides) GameConfigOverrideItem(entry),
        const GameConfigResetAllItem(),
      ]);
  }
}

const _paddleLabels = <String, String>{
  'LeftPaddle1': 'Left paddle (L4)',
  'LeftPaddle2': 'Left paddle (L5)',
  'RightPaddle1': 'Right paddle (R4)',
  'RightPaddle2': 'Right paddle (R5)',
};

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
              : '${system.name} — Advanced',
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

final _leadingOptions = <String, List<EnhancementOption>>{
  optiscaler.id: const [optiscalerUpscaler, optiscalerQuality],
  mako.id: const [makoLoad, makoOutput],
};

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

    if (controllerOverride.gyro case final gyro?) {
      final global = globalController?.gyro ?? GyroConfig.off;
      add(
        category,
        const GameConfigGyroModeItem(),
        LucideIcons.compass,
        gameConfigGyroModeLabel(strings, gyro.mode),
        gameConfigGyroModeLabel(strings, global.mode),
      );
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

  return List.unmodifiable(entries);
}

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
      GyroMode.off => 'Off',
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
      'off' => 'Off',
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
  GameConfigGpuManualItem() => true,
  GameConfigHdrItem() => true,
  GameConfigUnavailableItem() => false,
  GameConfigOverrideItem() => true,
  GameConfigControllerTargetItem() => true,
  GameConfigGyroModeItem() => true,
  GameConfigGyroActivationItem() => true,
  GameConfigGyroSensitivityItem() => true,
  GameConfigGyroInvertYItem() => true,
  GameConfigPaddleItem() => true,
  GameConfigResetAllItem() => hasOverrides,
};
