// Where the "Optimise this game" assistant stands.

import 'package:flutter/foundation.dart';

@immutable
sealed class GameTuning {
  const GameTuning();
}

final class TuningIdle extends GameTuning {
  const TuningIdle();

  @override
  bool operator ==(Object other) => other is TuningIdle;

  @override
  int get hashCode => (TuningIdle).hashCode;
}

final class TuningRunning extends GameTuning {
  const TuningRunning(this.gameId, {this.watts});

  final String gameId;

  /// The power limit being tried; null while the first one is read.
  final int? watts;

  @override
  bool operator ==(Object other) =>
      other is TuningRunning && other.gameId == gameId && other.watts == watts;

  @override
  int get hashCode => Object.hash(gameId, watts);
}

/// [watts] is the lowest limit that kept the pace of [gameId].
final class TuningDone extends GameTuning {
  const TuningDone(this.gameId, {required this.watts});

  final String gameId;
  final int watts;

  @override
  bool operator ==(Object other) =>
      other is TuningDone && other.gameId == gameId && other.watts == watts;

  @override
  int get hashCode => Object.hash(gameId, watts);
}
