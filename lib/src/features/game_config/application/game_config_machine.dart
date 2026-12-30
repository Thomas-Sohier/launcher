// What the machine reports to the game configuration: which rows it can
// apply, and the values it offers. Nothing here is a made-up default.

import 'dart:math' as math;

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
import 'package:switch_launcher/src/providers/frame_rate_providers.dart';
import 'package:switch_launcher/src/providers/game_resolution_providers.dart';
import 'package:switch_launcher/src/providers/hardware_tuning_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

/// What the game configuration shows of the machine.
const gameConfigReadings = {
  MachineReading.levels,
  MachineReading.display,
  MachineReading.epp,
  MachineReading.toggles,
  MachineReading.enhancements,
};

final gameConfigMachineProvider = Provider<GameConfigMachine>((ref) {
  final cpuFreqAsync = ref.watch(cpuFreqRangeProvider);
  final apuPowerAsync = ref.watch(apuPowerCapabilitiesProvider);
  final gpuBoundsAsync = ref.watch(gpuClockBoundsProvider);
  final readingsDone = ref.watch(
    machineReadingsProvider.select(
      (done) => done.containsAll(gameConfigReadings),
    ),
  );
  return GameConfigMachine(
    read:
        readingsDone &&
        !cpuFreqAsync.isLoading &&
        !apuPowerAsync.isLoading &&
        !gpuBoundsAsync.isLoading,
    // Only the performance/hardware slice is used here so audio/brightness
    // updates do not rebuild the game configuration page.
    quick: ref.watch(
      quickSettingsProvider.select(
        (q) => QuickSettings(
          profiles: q.profiles,
          profile: q.profile,
          tdp: q.tdp,
          gpuClock: q.gpuClock,
          cpuBoost: q.cpuBoost,
          smtEnabled: q.smtEnabled,
          cpuCores: q.cpuCores,
        ),
      ),
    ),
    display: ref.watch(perfMenuProvider.select((menu) => menu.display)),
    overlayAvailable: ref.watch(perfOverlayPortProvider).isAvailable,
    frameRateAvailable: ref.watch(frameRatePortProvider).isSupported,
    physicalCores: ref.watch(
      cpuTopologyProvider.select((t) => t.value?.physicalCoreCount ?? 0),
    ),
    eppOptions: ref.watch(eppStateProvider.select((epp) => epp.options)),
    screen: ref.watch(gameResolutionPortProvider).isSupported
        ? ref.watch(screenPixelsProvider)()
        : null,
    cpuFreq: cpuFreqAsync.value,
    apuPower: apuPowerAsync.value ?? ApuPowerCapabilities.unsupported,
    gpuClockBounds: gpuBoundsAsync.value,
  );
});

/// What the machine reports, for the choices and the dimmed rows. [read] is
/// false until the page has read it: before that nothing is declared missing.
@immutable
class GameConfigMachine {
  const GameConfigMachine({
    this.read = false,
    this.quick = QuickSettings.unavailable,
    this.display = DisplayPerfState.unavailable,
    this.overlayAvailable = false,
    this.frameRateAvailable = false,
    this.physicalCores = 0,
    this.eppOptions = const [],
    this.screen,
    this.cpuFreq,
    this.apuPower = ApuPowerCapabilities.unsupported,
    this.gpuClockBounds,
  });

  final bool read;
  final QuickSettings quick;
  final DisplayPerfState display;
  final bool overlayAvailable;
  final bool frameRateAvailable;

  /// 0 = unknown.
  final int physicalCores;
  final List<String> eppOptions;

  /// Size of the screen in pixels, where games can draw smaller; else null.
  final PixelSize? screen;

  /// CPU max frequency bounds, or null when unsupported.
  final CpuFreqRange? cpuFreq;

  /// APU 3-tier power and thermal limit capabilities.
  final ApuPowerCapabilities apuPower;

  /// GPU min/max clock range bounds, or null when unsupported.
  final GpuClockBounds? gpuClockBounds;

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
      PerfField.cpuAffinityCores ||
      PerfField.displayScalePercent ||
      PerfField.vramLimitMb => true,
      PerfField.tdpBoostCapped =>
        apuPower.supportsSppt || apuPower.supportsFppt,
      PerfField.tdpSpptWatts => apuPower.supportsSppt,
      PerfField.tdpFpptWatts => apuPower.supportsFppt,
      PerfField.thermalLimitC => apuPower.supportsThermalLimit,
      PerfField.autoTdpEnabled || PerfField.autoTdpMinWatts =>
        frameRateAvailable && (quick.tdp != null || hasCustomMode),
      PerfField.gpuClockMinMhz => gpuClockBounds != null,
      PerfField.cpuMaxFreqMhz => cpuFreq != null,
    };
    if (supported) return null;
    if ((field == PerfField.autoTdpEnabled ||
            field == PerfField.autoTdpMinWatts) &&
        !frameRateAvailable &&
        (quick.tdp != null || hasCustomMode)) {
      return 'This session gives no frame rate';
    }
    return perfUnavailableReason(field, display);
  }

  @override
  bool operator ==(Object other) =>
      other is GameConfigMachine &&
      other.read == read &&
      other.quick == quick &&
      other.display == display &&
      other.overlayAvailable == overlayAvailable &&
      other.frameRateAvailable == frameRateAvailable &&
      other.physicalCores == physicalCores &&
      other.screen == screen &&
      other.cpuFreq == cpuFreq &&
      other.apuPower == apuPower &&
      other.gpuClockBounds == gpuClockBounds &&
      listEquals(other.eppOptions, eppOptions);

  @override
  int get hashCode => Object.hash(
    read,
    quick,
    display,
    overlayAvailable,
    frameRateAvailable,
    physicalCores,
    Object.hashAll(eppOptions),
    screen,
    cpuFreq,
    apuPower,
    gpuClockBounds,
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
  int? currentSplWatts,
  int? currentSpptWatts,
  int? currentGpuMaxMhz,
  int? currentTdpWatts,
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
      choices = const [false, true];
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
    case PerfField.vramLimitMb:
      choices = const [
        2048,
        2560,
        3072,
        3584,
        4096,
        4608,
        5120,
        5632,
        6144,
        6656,
        7168,
        7680,
        8192,
        9216,
        10240,
        11264,
        12288,
      ];
    case PerfField.tdpBoostCapped:
    case PerfField.autoTdpEnabled:
      choices = const [false, true];
    case PerfField.tdpSpptWatts:
      final max = machine.apuPower.effectiveMaxSpptWatts;
      final min = math.min(
        max,
        math.max(machine.apuPower.effectiveMinSpptWatts, currentSplWatts ?? 0),
      );
      choices = [for (var w = min; w <= max; w++) w];
    case PerfField.tdpFpptWatts:
      final max = machine.apuPower.effectiveMaxFpptWatts;
      final floor = currentSpptWatts ?? currentSplWatts ?? 0;
      final min = math.min(
        max,
        math.max(machine.apuPower.effectiveMinFpptWatts, floor),
      );
      choices = [for (var w = min; w <= max; w++) w];
    case PerfField.autoTdpMinWatts:
      final (:min, :max) = machine.tdpBounds;
      final cap = currentTdpWatts != null ? math.min(20, currentTdpWatts) : 20;
      final upper = math.max(min, math.min(cap, max));
      choices = [for (var w = min; w <= upper; w++) w];
    case PerfField.thermalLimitC:
      final minT = machine.apuPower.minTempC;
      final maxT = machine.apuPower.maxTempC;
      choices = [
        for (final c in const [65, 70, 75, 80, 85, 90, 95])
          if (c >= minT && c <= maxT) c,
      ];
    case PerfField.gpuClockMinMhz:
      final bounds = machine.gpuClockBounds;
      final maxMhz = bounds == null
          ? 0
          : math.max(
              bounds.minMhz,
              currentGpuMaxMhz != null
                  ? math.min(bounds.maxMhz, currentGpuMaxMhz)
                  : bounds.maxMhz,
            );
      choices = [
        if (bounds != null) ...[
          if (!isGlobal) 0,
          for (var mhz = bounds.minMhz; mhz < maxMhz; mhz += 100) mhz,
          maxMhz,
        ],
      ];
    case PerfField.cpuMaxFreqMhz:
      final freq = machine.cpuFreq;
      final floor = freq == null ? 0 : math.max(freq.minMhz, 1200);
      choices = [
        if (freq != null) ...[
          if (!isGlobal) 0,
          for (var mhz = floor; mhz < freq.maxMhz; mhz += 200) mhz,
          freq.maxMhz,
        ],
      ];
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

/// Safe starting choice when stepping off `null` (Automatic) with →, or null
/// when the field should simply advance to the next choice in [choices].
Object? initialChoiceFromAuto(
  PerfField field, {
  required List<Object?> choices,
  int? currentSplWatts,
}) {
  final numbers = [
    for (final choice in choices)
      if (choice is int && choice > 0) choice,
  ];
  if (numbers.isEmpty) return null;
  int nearest(int target) => numbers.reduce(
    (a, b) => (a - target).abs() <= (b - target).abs() ? a : b,
  );
  return switch (field) {
    PerfField.tdpWatts => nearest(currentSplWatts ?? 15),
    PerfField.thermalLimitC => nearest(GamePerfProfile.defaultThermalLimitC),
    PerfField.cpuMaxFreqMhz =>
      numbers.length >= 2 ? numbers[numbers.length - 2] : numbers.last,
    PerfField.tdpSpptWatts => nearest(
      currentSplWatts != null ? currentSplWatts + 2 : 17,
    ),
    PerfField.tdpFpptWatts => nearest(
      currentSplWatts != null ? currentSplWatts + 5 : 20,
    ),
    _ => null,
  };
}

/// Segments and switches: one place per value, none for « inherit ».
bool _drawnAsSegments(PerfField field) =>
    segmentedPerfFields.contains(field) || togglePerfFields.contains(field);
