// UI state layer — the volume / brightness indicator.
//
// Each change of the volume (hardware keys, quick menu) or of the brightness
// shows the new level for a moment in a small box at the top left, where the
// Legion Go's volume keys are. One level at a time, no history.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which level the indicator shows.
enum LevelKind { volume, brightness }

/// A level between 0 and 1.
@immutable
class LevelOsd {
  const LevelOsd(this.kind, this.value);

  final LevelKind kind;
  final double value;

  @override
  bool operator ==(Object other) =>
      other is LevelOsd && kind == other.kind && value == other.value;

  @override
  int get hashCode => Object.hash(kind, value);
}

final levelOsdProvider = NotifierProvider<LevelOsdNotifier, LevelOsd?>(
  LevelOsdNotifier.new,
);

class LevelOsdNotifier extends Notifier<LevelOsd?> {
  LevelOsdNotifier({this.duration = const Duration(milliseconds: 1500)});

  /// How long the box stays after the last change; injected for tests.
  final Duration duration;

  Timer? _timer;

  @override
  LevelOsd? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  /// Shows [value] for [kind]; each new change restarts the delay.
  void show(LevelKind kind, double value) {
    final level = LevelOsd(kind, value.clamp(0.0, 1.0));
    _timer?.cancel();
    state = level;
    _timer = Timer(duration, () => state = null);
  }

  void clear() {
    _timer?.cancel();
    state = null;
  }
}
