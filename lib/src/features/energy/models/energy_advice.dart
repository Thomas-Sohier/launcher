// What would save battery in the game on screen, from the settings in force and
// from what was measured: pure, one line each, the most useful first.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';

@immutable
sealed class EnergyAdvice {
  const EnergyAdvice();
}

/// The game takes everything the power limit gives.
final class LimitFrames extends EnergyAdvice {
  const LimitFrames();

  @override
  bool operator ==(Object other) => other is LimitFrames;

  @override
  int get hashCode => (LimitFrames).hashCode;
}

/// The frame limit keeps the screen above its lowest rate.
final class SlowerScreen extends EnergyAdvice {
  const SlowerScreen({required this.hz, required this.lowest});

  final int hz;
  final int lowest;

  @override
  bool operator ==(Object other) =>
      other is SlowerScreen && other.hz == hz && other.lowest == lowest;

  @override
  int get hashCode => Object.hash(hz, lowest);
}

/// The graphics processor is far from busy: a lower limit may do.
final class LowerTdp extends EnergyAdvice {
  const LowerTdp({required this.gpuPercent, required this.watts});

  final int gpuPercent;

  /// The limit to try.
  final int watts;

  @override
  bool operator ==(Object other) =>
      other is LowerTdp &&
      other.gpuPercent == gpuPercent &&
      other.watts == watts;

  @override
  int get hashCode => Object.hash(gpuPercent, watts);
}

final class DimScreen extends EnergyAdvice {
  const DimScreen(this.percent);

  final int percent;

  @override
  bool operator ==(Object other) =>
      other is DimScreen && other.percent == percent;

  @override
  int get hashCode => percent.hashCode;
}

/// Under this average load, two watts less seldom cost a frame.
const _idleGpuPercent = 65;
const _brightPercent = 70;
const _maxAdvice = 2;

/// Nothing while plugged in. [fpsLimit] is 0 without limit; what cannot be read
/// is null and gives no advice. [measured] is the average of the game under
/// these very limits.
List<EnergyAdvice> energyAdvice({
  required bool onBattery,
  int? tdpWatts,
  int? minTdpWatts,
  int? fpsLimit,
  int? refreshRate,
  List<int> screenRates = const [],
  int? brightnessPercent,
  PowerAverage? measured,
}) {
  if (!onBattery) return const [];
  final lowest = screenRates.isEmpty
      ? null
      : screenRates.reduce((a, b) => a < b ? a : b);
  final gpu = measured != null && measured.minutes >= GameEnergy.minMinutes
      ? measured.gpuPercent?.round()
      : null;
  return List.unmodifiable(
    <EnergyAdvice>[
      if (fpsLimit == 0)
        const LimitFrames()
      else if (refreshRate != null && lowest != null && refreshRate > lowest)
        SlowerScreen(hz: refreshRate, lowest: lowest),
      // Without a frame limit, a quiet GPU waits for the processor.
      if (gpu != null &&
          gpu < _idleGpuPercent &&
          fpsLimit != null &&
          fpsLimit > 0 &&
          tdpWatts != null &&
          minTdpWatts != null &&
          tdpWatts - 2 >= minTdpWatts)
        LowerTdp(gpuPercent: gpu, watts: tdpWatts - 2),
      if (brightnessPercent != null && brightnessPercent > _brightPercent)
        DimScreen(brightnessPercent),
    ].take(_maxAdvice),
  );
}
