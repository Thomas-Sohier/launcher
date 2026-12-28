// Interactive overscan safe-area calibration modal state.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

@immutable
class OverscanCalibrationState implements LauncherModal {
  OverscanCalibrationState({
    required double initialFraction,
    required double fraction,
  }) : initialFraction = _clamp(initialFraction),
       fraction = _clamp(fraction);

  /// Range matches `overscan_safe_area_fraction` calibration limits (0 %–10 %).
  static const double minFraction = 0.0;
  static const double maxFraction = 0.10;
  static const double step = 0.005;
  static const double largeStep = 0.02;

  final double initialFraction;
  final double fraction;

  static double _clamp(double value) =>
      ((value.clamp(minFraction, maxFraction) * 1000).round()) / 1000;

  OverscanCalibrationState adjusted(double delta) => OverscanCalibrationState(
    initialFraction: initialFraction,
    fraction: fraction + delta,
  );

  OverscanCalibrationState reset() => OverscanCalibrationState(
    initialFraction: initialFraction,
    fraction: minFraction,
  );

  /// Current margin formatted as a percentage (e.g. `5.0 %`).
  String get formattedPercent => '${(fraction * 100).toStringAsFixed(1)} %';

  @override
  bool operator ==(Object other) =>
      other is OverscanCalibrationState &&
      other.initialFraction == initialFraction &&
      other.fraction == fraction;

  @override
  int get hashCode => Object.hash(initialFraction, fraction);
}
