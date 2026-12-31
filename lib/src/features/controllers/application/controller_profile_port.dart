import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';

/// Which gyroscope fallback controls the active backend actually honors.
///
/// Backends whose profile schema lacks activation triggers, Y-axis inversion,
/// or right-stick sensitivity (e.g. InputPlumber 0.86.1 `DeviceProfile` v1)
/// report `false` so the UI hides controls that would have no effect.
@immutable
final class GyroFallbackCapabilities {
  const GyroFallbackCapabilities({
    this.supportsActivation = true,
    this.supportsInvertY = true,
    this.supportsStickSensitivity = true,
  });

  final bool supportsActivation;
  final bool supportsInvertY;
  final bool supportsStickSensitivity;

  @override
  bool operator ==(Object other) =>
      other is GyroFallbackCapabilities &&
      other.supportsActivation == supportsActivation &&
      other.supportsInvertY == supportsInvertY &&
      other.supportsStickSensitivity == supportsStickSensitivity;

  @override
  int get hashCode => Object.hash(
    supportsActivation,
    supportsInvertY,
    supportsStickSensitivity,
  );
}

/// Optional platform capability for switching the virtual gamepad target,
/// remapping hardware back paddles (`LeftPaddle1/2`, `RightPaddle1/2/3`), and
/// configuring gyroscope fallback mappings.
abstract interface class ControllerProfilePort {
  /// Whether this backend supports runtime target/paddle/gyro changes.
  bool get isSupported;

  /// Which gyroscope fallback options this backend honors.
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

  /// Switches the virtual gamepad target (`xb360` or `ds5`).
  Future<void> setTargetGamepad(GamepadTarget target);

  /// Applies back-paddle button remappings (source paddle name -> target
  /// gamepad button name). Pass an empty map to clear custom remappings.
  Future<void> setPaddleMappings(Map<String, String> mappings);

  /// Applies gyroscope fallback configuration (`asMouse` / `asRightStick`), or
  /// clears fallback mapping when mode is `off` or `native`.
  Future<void> setGyroConfig(GyroConfig config);

  /// Enables or disables keyboard navigation mapping (D-pad & left stick ->
  /// arrow keys, A -> Enter, B -> Escape).
  // ignore: avoid_positional_boolean_parameters
  Future<void> setKeyboardNav(bool enabled);
}

/// Fallback implementation when the input backend does not expose virtual
/// target switching, back-paddle remapping, or gyro fallback.
final class UnsupportedControllerProfile implements ControllerProfilePort {
  const UnsupportedControllerProfile();

  @override
  bool get isSupported => false;

  @override
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {}

  @override
  Future<void> setGyroConfig(GyroConfig config) async {}

  @override
  Future<void> setKeyboardNav(bool enabled) async {}
}
