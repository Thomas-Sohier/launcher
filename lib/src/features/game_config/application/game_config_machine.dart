// What the machine reports to the game configuration: which rows it can
// apply, and the values it offers. Nothing here is a made-up default.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_port.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/game_resolution_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

/// What the game configuration shows of the machine.
const gameConfigReadings = {
  MachineReading.levels,
  MachineReading.display,
  MachineReading.epp,
  MachineReading.toggles,
  MachineReading.enhancements,
};

final gameConfigMachineProvider = Provider<GameConfigMachine>(
  (ref) => GameConfigMachine(
    read: ref.watch(
      machineReadingsProvider.select(
        (done) => done.containsAll(gameConfigReadings),
      ),
    ),
    quick: ref.watch(quickSettingsProvider),
    display: ref.watch(perfMenuProvider.select((menu) => menu.display)),
    overlayAvailable: ref.watch(perfOverlayPortProvider).isAvailable,
    physicalCores: ref.watch(
      cpuTopologyProvider.select((t) => t.value?.physicalCoreCount ?? 0),
    ),
    eppOptions: ref.watch(eppStateProvider.select((epp) => epp.options)),
    screen: ref.watch(gameResolutionPortProvider).isSupported
        ? ref.watch(screenPixelsProvider)()
        : null,
  ),
);

/// What the machine reports, for the choices and the dimmed rows. [read] is
/// false until the page has read it: before that nothing is declared missing.
@immutable
class GameConfigMachine {
  const GameConfigMachine({
    this.read = false,
    this.quick = QuickSettings.unavailable,
    this.display = DisplayPerfState.unavailable,
    this.overlayAvailable = false,
    this.physicalCores = 0,
    this.eppOptions = const [],
    this.screen,
  });

  final bool read;
  final QuickSettings quick;
  final DisplayPerfState display;
  final bool overlayAvailable;

  /// 0 = unknown.
  final int physicalCores;
  final List<String> eppOptions;

  /// Size of the screen in pixels, where games can draw smaller; else null.
  final PixelSize? screen;

  bool get hasCustomMode => quick.profiles.contains(customProfile);

  /// Limits of the TDP slider. The real ones exist only while the custom mode
  /// is on; until then these wide bounds, brought back into the machine's own
  /// range when the value is applied (`PerfWriter`).
  ({int min, int max}) get tdpBounds => switch (quick.tdp) {
    final tdp? => (min: tdp.min, max: tdp.max),
    null => (min: 5, max: 40),
  };

  /// Why the machine cannot apply [field] (AppStrings key), null when it can.
  String? missingReason(PerfField field) {
    if (!read) return null;
    final supported = switch (field) {
      PerfField.performanceProfile => quick.hasProfiles,
      PerfField.tdpWatts => quick.tdp != null || hasCustomMode,
      PerfField.gpuClockMhz => quick.gpuClock != null,
      PerfField.cpuBoost => quick.cpuBoost != null,
      PerfField.smtEnabled => quick.smtEnabled != null,
      PerfField.cpuCores => quick.cpuCores != null,
      PerfField.epp => eppOptions.length >= 2,
      PerfField.fpsLimit => display.fpsLimit != null,
      PerfField.refreshRate =>
        display.refreshRate != null && display.screenRates.isNotEmpty,
      PerfField.scalingFilter => display.scalingFilter != null,
      PerfField.scalingMode => display.scalingMode != null,
      PerfField.sharpness => display.sharpness != null,
      PerfField.allowTearing => display.allowTearing != null,
      PerfField.vrs => display.vrs != null,
      PerfField.renderScalePercent => screen != null,
      PerfField.perfOverlayLevel => overlayAvailable,
      // Applied by the launcher itself when the game starts.
      PerfField.cpuAffinityCores || PerfField.displayScalePercent => true,
    };
    return supported ? null : perfUnavailableReason(field, display);
  }

  @override
  bool operator ==(Object other) =>
      other is GameConfigMachine &&
      other.read == read &&
      other.quick == quick &&
      other.display == display &&
      other.overlayAvailable == overlayAvailable &&
      other.physicalCores == physicalCores &&
      other.screen == screen &&
      listEquals(other.eppOptions, eppOptions);

  @override
  int get hashCode => Object.hash(
    read,
    quick,
    display,
    overlayAvailable,
    physicalCores,
    Object.hashAll(eppOptions),
    screen,
  );
}

/// Offered choices for a [PerfField], from what the machine reports. `null`
/// means Automatic / inherit; [current] is always among them, even when the
/// machine no longer offers it.
List<Object?> perfFieldChoices(
  PerfField field, {
  required GameConfigMachine machine,
  bool isGlobal = false,
  Object? current,
}) {
  final quick = machine.quick;
  final List<Object?> choices;
  switch (field) {
    case PerfField.performanceProfile:
      const known = ['low-power', 'balanced', 'performance', customProfile];
      final reported = quick.profiles;
      choices = reported.isEmpty
          ? known
          : [
              ...known.where(reported.contains),
              ...reported.where((id) => !known.contains(id)),
            ];
    case PerfField.tdpWatts:
      final (:min, :max) = machine.tdpBounds;
      choices = [for (var w = min; w <= max; w++) w];
    case PerfField.gpuClockMhz:
      final gpu = quick.gpuClock;
      choices = [
        if (gpu != null) ...[
          for (
            var mhz = gpu.min;
            mhz < gpu.effectiveMax;
            mhz += GpuClockRange.step
          )
            mhz,
          gpu.effectiveMax,
        ],
      ];
    case PerfField.cpuBoost:
    case PerfField.smtEnabled:
    case PerfField.allowTearing:
      choices = const [true, false];
    case PerfField.cpuAffinityCores:
      final limit = machine.physicalCores > 0 ? machine.physicalCores : 16;
      choices = [
        // Global mode uses null for automatic/all cores; Per-game mode uses 0
        // to explicitly override a limited global setting back to all cores.
        if (!isGlobal) 0,
        for (var c = 1; c <= limit; c++) c,
      ];
    case PerfField.fpsLimit:
      choices = PerfMenuNotifier.fpsPresetsFor(machine.display.screenRates);
    case PerfField.refreshRate:
      choices = PerfMenuNotifier.refreshPresetsFor(machine.display.screenRates);
    case PerfField.scalingMode:
      choices = ScalingMode.values;
    case PerfField.scalingFilter:
      choices = ScalingFilter.values;
    case PerfField.sharpness:
      choices = [for (var s = 0; s <= DisplayPerfPort.maxSharpness; s++) s];
    case PerfField.renderScalePercent:
      choices = gameRenderScales;
    case PerfField.displayScalePercent:
      choices = const [100, 125, 150, 175, 200, 225, 250];
    case PerfField.vrs:
      choices = VrsMode.values;
    case PerfField.perfOverlayLevel:
      choices = PerfOverlayLevel.values;
    case PerfField.cpuCores:
      final cores = quick.cpuCores;
      choices = [
        if (cores != null)
          for (var c = cores.min; c <= cores.max; c++) c,
      ];
    case PerfField.epp:
      choices = machine.eppOptions;
  }
  // A saved number out of the machine's list goes to its place, not the end.
  var known = choices;
  if (current != null && !choices.contains(current)) {
    known = [...choices, current];
    if (current is int) known.sort((a, b) => (a! as int).compareTo(b! as int));
  }
  // In a game, "inherit" is Y / "Restore", and a segmented row has no segment
  // for it: it is only offered there while nothing is chosen.
  return [
    if (current == null || isGlobal && !_drawnAsSegments(field)) null,
    ...known,
  ];
}

/// Segments and switches: one place per value, none for « inherit ».
bool _drawnAsSegments(PerfField field) =>
    segmentedPerfFields.contains(field) || togglePerfFields.contains(field);
