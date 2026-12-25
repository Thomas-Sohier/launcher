// What a game draws from the battery, one average per power limit.

import 'dart:math';

import 'package:flutter/foundation.dart';

/// Running average over the last minutes played, one sample per minute.
@immutable
class PowerAverage {
  const PowerAverage({
    required this.minutes,
    required this.watts,
    this.gpuPercent,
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

  PowerAverage plus(double sampleWatts, int? sampleGpu) {
    final n = min(minutes + 1, window);
    final gpu = gpuPercent;
    return PowerAverage(
      minutes: n,
      watts: watts + (sampleWatts - watts) / n,
      gpuPercent: switch ((gpu, sampleGpu)) {
        (_, null) => gpu,
        (null, final sample?) => sample.toDouble(),
        (final gpu?, final sample?) => gpu + (sample - gpu) / n,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PowerAverage &&
      other.minutes == minutes &&
      other.watts == watts &&
      other.gpuPercent == gpuPercent;

  @override
  int get hashCode => Object.hash(minutes, watts, gpuPercent);

  @override
  String toString() => 'PowerAverage($minutes min, $watts W, GPU $gpuPercent)';
}

@immutable
class GameEnergy {
  GameEnergy([Map<int, PowerAverage> byTdp = const {}])
    : byTdp = Map.unmodifiable(byTdp);

  /// Key of the minutes played without a TDP of our own (`balanced`…).
  static const noTdp = 0;

  /// Fewer minutes say more about a loading screen than about the game.
  static const minMinutes = 5;

  /// By power limit in watts, or [noTdp].
  final Map<int, PowerAverage> byTdp;

  GameEnergy plus({required int? tdpWatts, required double watts, int? gpu}) {
    final key = tdpWatts ?? noTdp;
    final before = byTdp[key];
    return GameEnergy({
      ...byTdp,
      key: before == null
          ? PowerAverage(minutes: 1, watts: watts, gpuPercent: gpu?.toDouble())
          : before.plus(watts, gpu),
    });
  }

  /// Average draw over every limit, null while too little was played.
  double? get watts {
    final minutes = byTdp.values.fold(0, (sum, a) => sum + a.minutes);
    if (minutes < minMinutes) return null;
    return byTdp.values.fold(.0, (sum, a) => sum + a.watts * a.minutes) /
        minutes;
  }

  /// The [count] limits played the longest, lowest first.
  List<(int, PowerAverage)> mostPlayed(int count) {
    final known = [
      for (final MapEntry(:key, :value) in byTdp.entries)
        if (key != noTdp && value.minutes >= minMinutes) (key, value),
    ]..sort((a, b) => b.$2.minutes.compareTo(a.$2.minutes));
    return known.take(count).toList()..sort((a, b) => a.$1.compareTo(b.$1));
  }

  @override
  bool operator ==(Object other) =>
      other is GameEnergy && mapEquals(other.byTdp, byTdp);

  @override
  int get hashCode => Object.hashAllUnordered(
    byTdp.entries.map((e) => Object.hash(e.key, e.value)),
  );

  @override
  String toString() => 'GameEnergy($byTdp)';
}

/// How long a full battery of [wattHours] lasts at [watts].
Duration? fullChargeAt(double watts, double? wattHours) =>
    wattHours == null || watts <= 0
    ? null
    : Duration(minutes: (wattHours / watts * 60).round());
