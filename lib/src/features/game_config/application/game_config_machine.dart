// What the machine reports to the game configuration: which rows it can
// apply, and the values it offers. Nothing here is a made-up default.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

/// Whether the machine has been read for this page since the start.
final gameConfigMachineReadProvider =
    NotifierProvider<GameConfigMachineRead, bool>(GameConfigMachineRead.new);

class GameConfigMachineRead extends Notifier<bool> {
  @override
  bool build() => false;

  /// Reads everything the page shows; called when it opens, so it never
  /// depends on the quick menu having been opened before.
  Future<void> refresh() async {
    await Future.wait([
      ref.read(quickSettingsProvider.notifier).load(),
      ref.read(perfMenuProvider.notifier).refreshLive(),
      ref.read(eppStateProvider.notifier).refresh(),
      ref.read(systemTogglesProvider.notifier).refresh(),
      ref.read(missingEnhancementsProvider.notifier).refresh(),
    ]);
    if (ref.mounted) state = true;
  }
}

final gameConfigMachineProvider = Provider<GameConfigMachine>(
  (ref) => GameConfigMachine(
    read: ref.watch(gameConfigMachineReadProvider),
    quick: ref.watch(quickSettingsProvider),
    display: ref.watch(perfMenuProvider.select((menu) => menu.display)),
    overlayAvailable: ref.watch(perfOverlayPortProvider).isAvailable,
    physicalCores: ref.watch(
      cpuTopologyProvider.select((t) => t.value?.physicalCoreCount ?? 0),
    ),
    eppOptions: ref.watch(eppStateProvider.select((epp) => epp.options)),
  ),
);

/// Drawn as segments, one per value.
const _segmented = {
  PerfField.performanceProfile,
  PerfField.scalingFilter,
  PerfField.scalingMode,
  PerfField.vrs,
  PerfField.perfOverlayLevel,
  PerfField.cpuBoost,
  PerfField.smtEnabled,
  PerfField.allowTearing,
};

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
  });

  final bool read;
  final QuickSettings quick;
  final DisplayPerfState display;
  final bool overlayAvailable;

  /// 0 = unknown.
  final int physicalCores;
  final List<String> eppOptions;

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
      PerfField.perfOverlayLevel => overlayAvailable,
      // Applied by the launcher itself when the game starts.
      PerfField.cpuAffinityCores || PerfField.displayScalePercent => true,
    };
    if (supported) return null;
    return switch (field) {
      PerfField.fpsLimit ||
      PerfField.refreshRate ||
      PerfField.scalingFilter ||
      PerfField.scalingMode ||
      PerfField.sharpness ||
      PerfField.allowTearing ||
      PerfField.vrs ||
      PerfField.perfOverlayLevel => 'Not available in this session',
      _ => 'Not available on this machine',
    };
  }

  @override
  bool operator ==(Object other) =>
      other is GameConfigMachine &&
      other.read == read &&
      other.quick == quick &&
      other.display == display &&
      other.overlayAvailable == overlayAvailable &&
      other.physicalCores == physicalCores &&
      listEquals(other.eppOptions, eppOptions);

  @override
  int get hashCode => Object.hash(
    read,
    quick,
    display,
    overlayAvailable,
    physicalCores,
    Object.hashAll(eppOptions),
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
      choices = [
        0,
        ...[...machine.display.screenRates]..sort(),
      ];
    case PerfField.scalingMode:
      choices = ScalingMode.values;
    case PerfField.scalingFilter:
      choices = ScalingFilter.values;
    case PerfField.sharpness:
      choices = [for (var s = 0; s <= DisplayPerfPort.maxSharpness; s++) s];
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
    if (current == null || isGlobal && !_segmented.contains(field)) null,
    ...known,
  ];
}
