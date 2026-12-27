// What a game draws from the battery, one average per power and image limit.

import 'dart:math';

import 'package:flutter/foundation.dart';

/// Running average over the last minutes played, one sample per minute.
@immutable
class PowerAverage {
  const PowerAverage({
    required this.minutes,
    required this.watts,
    this.gpuPercent,
    this.brightnessPercent,
  });

  /// Beyond this, old minutes fade: a game whose settings changed is not held
  /// back by its past.
  static const window = 300;

  /// Minutes behind the average, at most [window].
  final int minutes;

  /// The whole machine, screen included.
  final double watts;

  /// GPU load, null when never reported.
  final double? gpuPercent;

  /// Brightness of the screen, null when never reported: it weighs as much as
  /// a few watts of power limit.
  final double? brightnessPercent;

  PowerAverage plus(
    double sampleWatts,
    int? sampleGpu, [
    int? sampleBrightness,
  ]) {
    final n = min(minutes + 1, window);
    double? next(double? average, int? sample) => switch ((average, sample)) {
      (_, null) => average,
      (null, final sample?) => sample.toDouble(),
      (final average?, final sample?) => average + (sample - average) / n,
    };
    return PowerAverage(
      minutes: n,
      watts: watts + (sampleWatts - watts) / n,
      gpuPercent: next(gpuPercent, sampleGpu),
      brightnessPercent: next(brightnessPercent, sampleBrightness),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PowerAverage &&
      other.minutes == minutes &&
      other.watts == watts &&
      other.gpuPercent == gpuPercent &&
      other.brightnessPercent == brightnessPercent;

  @override
  int get hashCode =>
      Object.hash(minutes, watts, gpuPercent, brightnessPercent);

  @override
  String toString() =>
      'PowerAverage($minutes min, $watts W, GPU $gpuPercent, '
      'screen $brightnessPercent)';
}

/// What was in force during a minute played: a power limit in watts, else the
/// mode of the console, and the limit of images per second.
@immutable
class EnergyKey implements Comparable<EnergyKey> {
  const EnergyKey({this.tdpWatts, this.mode, this.fpsLimit})
    : assert(tdpWatts == null || mode == null, 'a limit or a mode, not both');

  /// Neither known.
  static const unknown = EnergyKey();

  final int? tdpWatts;

  /// Identifier of the console's mode (`low-power`), when it decides alone.
  final String? mode;

  /// Null without a limit.
  final int? fpsLimit;

  bool get isKnown => tdpWatts != null || mode != null;

  /// Modes first, then by limit.
  @override
  int compareTo(EnergyKey other) {
    final byTdp = (tdpWatts ?? 0).compareTo(other.tdpWatts ?? 0);
    if (byTdp != 0) return byTdp;
    final byMode = (mode ?? '').compareTo(other.mode ?? '');
    return byMode != 0
        ? byMode
        : (fpsLimit ?? 1000).compareTo(other.fpsLimit ?? 1000);
  }

  @override
  bool operator ==(Object other) =>
      other is EnergyKey &&
      other.tdpWatts == tdpWatts &&
      other.mode == mode &&
      other.fpsLimit == fpsLimit;

  @override
  int get hashCode => Object.hash(tdpWatts, mode, fpsLimit);

  @override
  String toString() => 'EnergyKey(${tdpWatts ?? mode}, $fpsLimit FPS)';
}

@immutable
class GameEnergy {
  GameEnergy([Map<EnergyKey, PowerAverage> samples = const {}])
    : samples = Map.unmodifiable(samples);

  /// Fewer minutes say more about a loading screen than about the game.
  static const minMinutes = 5;

  final Map<EnergyKey, PowerAverage> samples;

  GameEnergy plus({
    required EnergyKey key,
    required double watts,
    int? gpu,
    int? brightness,
  }) {
    final before = samples[key];
    return GameEnergy({
      ...samples,
      key: before == null
          ? PowerAverage(
              minutes: 1,
              watts: watts,
              gpuPercent: gpu?.toDouble(),
              brightnessPercent: brightness?.toDouble(),
            )
          : before.plus(watts, gpu, brightness),
    });
  }

  /// Average draw over every limit, null while too little was played.
  double? get watts {
    final minutes = samples.values.fold(0, (sum, a) => sum + a.minutes);
    if (minutes < minMinutes) return null;
    return samples.values.fold(.0, (sum, a) => sum + a.watts * a.minutes) /
        minutes;
  }

  /// The [count] conditions played the longest, lowest limit first.
  List<(EnergyKey, PowerAverage)> mostPlayed(int count) {
    final known = [
      for (final MapEntry(:key, :value) in samples.entries)
        if (key.isKnown && value.minutes >= minMinutes) (key, value),
    ]..sort((a, b) => b.$2.minutes.compareTo(a.$2.minutes));
    return known.take(count).toList()..sort((a, b) => a.$1.compareTo(b.$1));
  }

  @override
  bool operator ==(Object other) =>
      other is GameEnergy && mapEquals(other.samples, samples);

  @override
  int get hashCode => Object.hashAllUnordered(
    samples.entries.map((e) => Object.hash(e.key, e.value)),
  );

  @override
  String toString() => 'GameEnergy($samples)';
}

/// How long a full battery of [wattHours] lasts at [watts].
Duration? fullChargeAt(double watts, double? wattHours) =>
    wattHours == null || watts <= 0
    ? null
    : Duration(minutes: (wattHours / watts * 60).round());
