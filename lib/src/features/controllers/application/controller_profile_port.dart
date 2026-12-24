import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';

/// Virtual gamepad target exposed by the input backend (e.g. InputPlumber).
enum GamepadTarget {
  /// Standard Xbox 360 virtual controller (broadest compatibility).
  xb360,

  /// DualSense virtual controller (exposes gyro and touchpad where supported).
  ds5,
}

/// Optional platform capability for switching the virtual gamepad target,
/// remapping hardware back paddles (`LeftPaddle1/2`, `RightPaddle1/2/3`), and
/// configuring gyroscope fallback mappings.
abstract interface class ControllerProfilePort {
  /// Whether this backend supports runtime target/paddle/gyro changes.
  bool get isSupported;

  /// Switches the virtual gamepad target (`xb360` or `ds5`).
  Future<void> setTargetGamepad(GamepadTarget target);

  /// Applies back-paddle button remappings (source paddle name -> target
  /// gamepad button name). Pass an empty map to clear custom remappings.
  Future<void> setPaddleMappings(Map<String, String> mappings);

  /// Applies gyroscope fallback configuration (`asMouse` / `asRightStick`), or
  /// clears fallback mapping when mode is `off` or `native`.
  Future<void> setGyroConfig(GyroConfig config);
}

/// Fallback implementation when the input backend does not expose virtual
/// target switching, back-paddle remapping, or gyro fallback.
final class UnsupportedControllerProfile implements ControllerProfilePort {
  const UnsupportedControllerProfile();

  @override
  bool get isSupported => false;

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {}

  @override
  Future<void> setGyroConfig(GyroConfig config) async {}
}
