import 'package:flutter/foundation.dart';

/// A configuration object compared by the content of [values]: every field,
/// collections element by element.
@immutable
abstract class ConfigValue {
  const ConfigValue();

  @protected
  List<Object?> get values;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConfigValue &&
          runtimeType == other.runtimeType &&
          _equals(values, other.values);

  @override
  int get hashCode => _hash(values);

  static bool _equals(Object? a, Object? b) {
    if (a is List<Object?> && b is List<Object?>) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_equals(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Set<Object?> && b is Set<Object?>) return setEquals(a, b);
    if (a is Map<Object?, Object?> && b is Map<Object?, Object?>) {
      return mapEquals(a, b);
    }
    return a == b;
  }

  static int _hash(Object? value) => switch (value) {
    final List<Object?> list => Object.hashAll(list.map(_hash)),
    final Set<Object?> set => Object.hashAllUnordered(set),
    final Map<Object?, Object?> map => Object.hashAllUnordered(
      map.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    _ => value.hashCode,
  };
}

/// The one of [choices] closest to [value]: a hand-written number snaps to an
/// offered one.
int nearestChoice(Iterable<int> choices, num value) =>
    choices.reduce((a, b) => (a - value).abs() <= (b - value).abs() ? a : b);

/// Clamps a numeric [raw] value to `[min, max]`, returning [fallback] when
/// missing, not a number, NaN, or infinite.
double clampFinite(Object? raw, double fallback, double min, double max) {
  if (raw is! num) return fallback;
  final value = raw.toDouble();
  if (!value.isFinite) return fallback;
  return value.clamp(min, max).toDouble();
}
