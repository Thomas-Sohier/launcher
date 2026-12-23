// Schema of the unified Game Configuration page, reused in both Global mode
// and Per-game override mode. Every row reads/writes through `PerfProfiles`.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';

export 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart'
    show formatEnhancementValue, formatPerfFieldValue;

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

/// Ordered rows of the unified game configuration page.
/// [includeResetAll] is true in Per-game mode only.
List<GameConfigItem> buildGameConfigItems({
  required bool includeResetAll,
  EnhancementGaps missing = const {},
  CatalogSourceKind? gameSource,
  bool includeControllerProfile = false,
}) {
  final isGlobal = !includeResetAll;
  final enhancementItems = <GameConfigItem>[];
  var firstEnhancementSection = true;

  for (final system in kEnhancements) {
    final sectionTitle = firstEnhancementSection
        ? 'Graphics & Upscaling'
        : system.name;

    if (missing[system.id] case final status?) {
      if (isGlobal) {
        enhancementItems.add(
          GameConfigEnhancementStatusItem(
            system: system,
            status: status,
            section: sectionTitle,
          ),
        );
        firstEnhancementSection = false;
      }
      // In Per-game mode, hide missing enhancement systems completely.
      continue;
    }

    // In Per-game mode, hide FSR 4 on non-Windows/Steam sources and hide
    // enhancements completely on desktop/other entries.
    if (!isGlobal && gameSource != null) {
      if (gameSource == CatalogSourceKind.desktop ||
          gameSource == CatalogSourceKind.other) {
        continue;
      }
      if (system.id == 'fsr4' &&
          gameSource != CatalogSourceKind.local &&
          gameSource != CatalogSourceKind.steam) {
        continue;
      }
    }

    final options = [
      for (final option in system.options)
        if (isGlobal || !option.globalOnly) option,
    ];
    if (options.isEmpty) continue;

    for (final (optIndex, option) in options.indexed) {
      enhancementItems.add(
        GameConfigEnhancementItem(
          option: option,
          section: optIndex == 0 ? sectionTitle : null,
        ),
      );
    }
    firstEnhancementSection = false;
  }

  return List.unmodifiable([
    // --- CPU & Performance ---
    GameConfigPerfItem(
      field: PerfField.performanceProfile,
      section: 'CPU & Performance',
      description: 'Hardware power profile requested while the game runs',
    ),
    GameConfigPerfItem(
      field: PerfField.tdpWatts,
      description: 'Power limit in watts (custom profile)',
    ),
    GameConfigPerfItem(
      field: PerfField.gpuClockMhz,
      description: 'Fixed GPU frequency in MHz, or Automatic',
    ),
    GameConfigPerfItem(
      field: PerfField.cpuBoost,
      description: 'Enables or disables CPU turbo boost',
    ),
    GameConfigPerfItem(
      field: PerfField.smtEnabled,
      description: 'Simultaneous multithreading (2 threads per core)',
    ),
    GameConfigPerfItem(
      field: PerfField.cpuAffinityCores,
      description:
          'Physical cores assigned to the game process (no kernel hotplug)',
    ),
    GameConfigPerfItem(
      field: PerfField.epp,
      description: 'Hints the CPU frequency governor (amd_pstate_epp)',
    ),

    // --- Display & Upscaling ---
    GameConfigPerfItem(
      field: PerfField.fpsLimit,
      section: 'Display & Upscaling',
    ),
    GameConfigPerfItem(field: PerfField.refreshRate),
    GameConfigPerfItem(field: PerfField.scalingMode),
    GameConfigPerfItem(field: PerfField.scalingFilter),
    GameConfigPerfItem(
      field: PerfField.sharpness,
      description: 'Used by FSR and NIS scaling filters',
    ),
    GameConfigPerfItem(field: PerfField.allowTearing),
    GameConfigPerfItem(
      field: PerfField.vrs,
      description: 'Variable rate shading',
    ),

    // --- Graphics & Enhancements (FSR 4, MAKO) ---
    ...enhancementItems,

    // --- System / Overlay ---
    GameConfigPerfItem(
      field: PerfField.perfOverlayLevel,
      section: 'System / Overlay',
    ),

    // --- Controllers (InputPlumber only) ---
    if (includeControllerProfile) ...[
      const GameConfigControllerTargetItem(section: 'Controllers'),
      for (final (i, paddle) in ControllerProfile.paddleButtons.indexed)
        GameConfigPaddleItem(
          paddle: paddle,
          section: i == 0 ? 'Back paddles' : null,
        ),
    ],

    if (includeResetAll) const GameConfigResetAllItem(),
  ]);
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
}) => switch (item) {
  GameConfigPerfItem(:final field) => switch (field) {
    PerfField.tdpWatts => effectiveProfile.performanceProfile == customProfile,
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
  GameConfigPaddleItem() => true,
  GameConfigResetAllItem() => hasOverrides,
};
