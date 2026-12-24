// A level shown by the volume / brightness indicator.

import 'package:flutter/foundation.dart';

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
