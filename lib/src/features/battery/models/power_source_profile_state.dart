// Runtime state of the automatic AC vs Battery performance profile.

import 'package:flutter/foundation.dart';

@immutable
sealed class PowerSourceProfileState {
  const PowerSourceProfileState();
}

/// Automatic AC vs Battery profile is inactive (disabled or no battery status).
final class PowerSourceProfileInactive extends PowerSourceProfileState {
  const PowerSourceProfileInactive();

  @override
  bool operator ==(Object other) => other is PowerSourceProfileInactive;

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() => 'PowerSourceProfileInactive()';
}

/// Automatic AC vs Battery profile is actively applied.
final class PowerSourceProfileActive extends PowerSourceProfileState {
  const PowerSourceProfileActive({
    required this.pluggedIn,
    required this.tdpWatts,
    required this.refreshRate,
  });

  final bool pluggedIn;
  final int tdpWatts;
  final int refreshRate;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PowerSourceProfileActive &&
          other.pluggedIn == pluggedIn &&
          other.tdpWatts == tdpWatts &&
          other.refreshRate == refreshRate;

  @override
  int get hashCode => Object.hash(pluggedIn, tdpWatts, refreshRate);

  @override
  String toString() =>
      'PowerSourceProfileActive(pluggedIn: $pluggedIn, $tdpWatts W, $refreshRate Hz)';
}

/// User manually adjusted a field managed by the AC/Battery profile; stay out
/// of the way until the power source (`pluggedIn`) changes.
final class PowerSourceProfileOverriddenUntilChange
    extends PowerSourceProfileState {
  const PowerSourceProfileOverriddenUntilChange({required this.pluggedIn});

  final bool pluggedIn;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PowerSourceProfileOverriddenUntilChange &&
          other.pluggedIn == pluggedIn;

  @override
  int get hashCode => Object.hash(runtimeType, pluggedIn);

  @override
  String toString() =>
      'PowerSourceProfileOverriddenUntilChange(pluggedIn: $pluggedIn)';
}
