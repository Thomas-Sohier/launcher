// How long the battery lasts under a power limit, from what was measured while
// playing: nothing is said before a first measure.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';

@immutable
class EnergyForecast {
  EnergyForecast({Map<int, double> wattsByTdp = const {}, this.fullWattHours})
    : _points = List.unmodifiable(
        <(int, double)>[
          for (final MapEntry(:key, :value) in wattsByTdp.entries) (key, value),
        ]..sort((a, b) => a.$1.compareTo(b.$1)),
      );

  const EnergyForecast._nothing() : _points = const [], fullWattHours = null;

  /// From the measures of [game], or of every game while it has none. Without
  /// [game], every game counts.
  factory EnergyForecast.from(
    Map<String, GameEnergy> log, {
    String? game,
    double? fullWattHours,
  }) {
    final own = game == null ? const <int, double>{} : _average([?log[game]]);
    return EnergyForecast(
      wattsByTdp: own.isEmpty ? _average(log.values) : own,
      fullWattHours: fullWattHours,
    );
  }

  /// Nothing measured yet.
  static const none = EnergyForecast._nothing();

  /// Measured draw of the whole machine by power limit, lowest limit first.
  final List<(int, double)> _points;
  final double? fullWattHours;

  static Map<int, double> _average(Iterable<GameEnergy> games) {
    final minutes = <int, int>{};
    final energy = <int, double>{};
    for (final game in games) {
      for (final MapEntry(:key, value: average) in game.samples.entries) {
        final tdp = key.tdpWatts;
        if (tdp == null) continue;
        minutes[tdp] = (minutes[tdp] ?? 0) + average.minutes;
        energy[tdp] = (energy[tdp] ?? 0) + average.watts * average.minutes;
      }
    }
    return {
      for (final MapEntry(key: tdp, value: count) in minutes.entries)
        if (count >= GameEnergy.minMinutes) tdp: energy[tdp]! / count,
    };
  }

  /// Draw of the machine at [tdpWatts], in watts; null when nothing was
  /// measured. Between two limits played, a line; beyond, one more watt of
  /// limit is taken for one more watt drawn.
  double? wattsAt(int tdpWatts) {
    if (_points.isEmpty) return null;
    final (firstTdp, firstWatts) = _points.first;
    if (tdpWatts <= firstTdp) return _floor(firstWatts - firstTdp + tdpWatts);
    for (var i = 1; i < _points.length; i++) {
      final (tdp, watts) = _points[i];
      if (tdpWatts > tdp) continue;
      final (beforeTdp, beforeWatts) = _points[i - 1];
      final share = (tdpWatts - beforeTdp) / (tdp - beforeTdp);
      return _floor(beforeWatts + (watts - beforeWatts) * share);
    }
    final (lastTdp, lastWatts) = _points.last;
    return _floor(lastWatts + tdpWatts - lastTdp);
  }

  /// The screen and the board alone: no limit goes under it.
  static double _floor(double watts) => watts < 4 ? 4 : watts;

  /// What [percent] of the battery lasts at [tdpWatts]; null when unknown.
  Duration? lifeAt(int tdpWatts, {int percent = 100}) =>
      switch ((wattsAt(tdpWatts), fullWattHours)) {
        (final watts?, final capacity?) => fullChargeAt(
          watts,
          capacity * percent / 100,
        ),
        _ => null,
      };

  @override
  bool operator ==(Object other) =>
      other is EnergyForecast &&
      other.fullWattHours == fullWattHours &&
      listEquals(other._points, _points);

  @override
  int get hashCode => Object.hash(fullWattHours, Object.hashAll(_points));
}

/// Estimates remaining battery time at [percent] for [game] from the measured
/// [log], battery capacity [fullWattHours], and optional [tdpWatts] limit.
/// Returns `null` when capacity, percentage, or measured data are unavailable.
Duration? estimateRemainingBattery(
  Map<String, GameEnergy> log, {
  required String game,
  required int percent,
  required double? fullWattHours,
  int? tdpWatts,
}) {
  if (fullWattHours == null || percent <= 0) return null;
  if (tdpWatts != null) {
    return EnergyForecast.from(
      log,
      game: game,
      fullWattHours: fullWattHours,
    ).lifeAt(tdpWatts, percent: percent);
  }
  final watts = log[game]?.watts;
  if (watts == null) return null;
  return fullChargeAt(watts, fullWattHours * percent / 100);
}
