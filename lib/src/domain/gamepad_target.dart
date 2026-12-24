/// Virtual gamepad target exposed by the input backend (e.g. InputPlumber).
enum GamepadTarget {
  /// Standard Xbox 360 virtual controller (broadest compatibility).
  xb360,

  /// DualSense virtual controller (exposes gyro and touchpad where supported).
  ds5,
}
