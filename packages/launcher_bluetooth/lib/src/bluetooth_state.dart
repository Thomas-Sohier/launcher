import 'package:launcher_bluetooth/src/bluetooth_device.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:meta/meta.dart';

/// Current state of the Bluetooth adapter and its known devices.
@immutable
sealed class BluetoothState {
  const BluetoothState();
}

/// No Bluetooth adapter or backend is available on this platform.
@immutable
final class BluetoothUnavailable extends BluetoothState {
  const BluetoothUnavailable();

  @override
  bool operator ==(Object other) => other is BluetoothUnavailable;

  @override
  int get hashCode => (BluetoothUnavailable).hashCode;
}

/// An adapter exists, but its radio is currently powered off.
@immutable
final class BluetoothPoweredOff extends BluetoothState {
  const BluetoothPoweredOff();

  @override
  bool operator ==(Object other) => other is BluetoothPoweredOff;

  @override
  int get hashCode => (BluetoothPoweredOff).hashCode;
}

/// The adapter is powered on and ready to scan, pair, or connect.
@immutable
final class BluetoothReady extends BluetoothState {
  const BluetoothReady({
    required this.devices,
    required this.scanning,
    this.busyAddress,
  });

  final List<BluetoothDevice> devices;
  final bool scanning;
  final String? busyAddress;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BluetoothReady &&
          other.scanning == scanning &&
          other.busyAddress == busyAddress &&
          valueListEquals(other.devices, devices);

  @override
  int get hashCode =>
      Object.hash(scanning, busyAddress, Object.hashAll(devices));
}

/// A recoverable error reported by the Bluetooth stack.
@immutable
final class BluetoothError extends BluetoothState {
  const BluetoothError(this.message);

  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BluetoothError && other.message == message;

  @override
  int get hashCode => Object.hash(BluetoothError, message);
}
