import 'package:flutter/foundation.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';

/// The controllers in use and what is known of their charge.
@immutable
class DetectedControllers {
  const DetectedControllers({
    this.devices = const [],
    this.batteries = const {},
    this.unmatchedBatteries = const [],
  });

  static const none = DetectedControllers();

  final List<InputDeviceInfo> devices;

  /// By input device path.
  final Map<String, ControllerBattery> batteries;

  /// Batteries of no listed device, such as detachable controller halves.
  final List<ControllerBattery> unmatchedBatteries;

  @override
  bool operator ==(Object other) =>
      other is DetectedControllers &&
      listEquals(other.devices, devices) &&
      mapEquals(other.batteries, batteries) &&
      listEquals(other.unmatchedBatteries, unmatchedBatteries);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(devices),
    Object.hashAllUnordered(batteries.values),
    Object.hashAll(unmatchedBatteries),
  );
}
