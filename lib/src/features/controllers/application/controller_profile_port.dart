/// Virtual gamepad target exposed by the input backend (e.g. InputPlumber).
enum GamepadTarget {
  /// Standard Xbox 360 virtual controller (broadest compatibility).
  xb360,

  /// DualSense virtual controller (exposes gyro and touchpad where supported).
  ds5,
}

/// Optional platform capability for switching the virtual gamepad target and
/// remapping hardware back paddles (`LeftPaddle1/2`, `RightPaddle1/2/3`).
abstract interface class ControllerProfilePort {
  /// Whether this backend supports runtime target/paddle changes.
  bool get isSupported;

  /// Switches the virtual gamepad target (`xb360` or `ds5`).
  Future<void> setTargetGamepad(GamepadTarget target);

  /// Applies back-paddle button remappings (source paddle name -> target
  /// gamepad button name). Pass an empty map to clear custom remappings.
  Future<void> setPaddleMappings(Map<String, String> mappings);
}

/// Fallback implementation when the input backend does not expose virtual
/// target switching or back-paddle remapping.
final class UnsupportedControllerProfile implements ControllerProfilePort {
  const UnsupportedControllerProfile();

  @override
  bool get isSupported => false;

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {}
}
