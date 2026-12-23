// Contract of Bluetooth controller discovery and pairing.
//
// No OS, D-Bus, or BlueZ types cross this boundary; platform implementations
// live next to this file and are selected in `providers/bluetooth_providers.dart`.

import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';

/// Raised by a [BluetoothPort] when an action fails.
///
/// [messageKey] is an English UI string key translated by `AppStrings`.
class BluetoothException implements Exception {
  const BluetoothException(this.messageKey, {this.cause});

  final String messageKey;
  final Object? cause;

  @override
  String toString() => cause == null ? messageKey : '$messageKey ($cause)';
}

abstract interface class BluetoothPort {
  /// Emits the current state when listened to, then each subsequent change.
  Stream<BluetoothState> watch();

  /// Turns the Bluetooth adapter radio on or off.
  Future<void> setPowered({required bool powered});

  /// Begins scanning for nearby Bluetooth devices.
  Future<void> startDiscovery();

  /// Stops an active Bluetooth discovery scan.
  Future<void> stopDiscovery();

  /// Pairs, trusts, and connects the device with [address].
  Future<void> pairAndConnect(String address);

  /// Connects an already-paired device with [address].
  Future<void> connect(String address);

  /// Disconnects a currently connected device with [address].
  Future<void> disconnect(String address);

  /// Removes (forgets) the paired device with [address].
  Future<void> remove(String address);

  /// Releases subscriptions and backend resources.
  Future<void> dispose();
}

/// Fallback used on platforms without a Bluetooth implementation or in tests.
class UnsupportedBluetooth implements BluetoothPort {
  const UnsupportedBluetooth();

  static const _unavailable = 'Bluetooth is not available on this device.';

  @override
  Stream<BluetoothState> watch() => Stream.value(const BluetoothUnavailable());

  @override
  Future<void> setPowered({required bool powered}) async =>
      throw const BluetoothException(_unavailable);

  @override
  Future<void> startDiscovery() async =>
      throw const BluetoothException(_unavailable);

  @override
  Future<void> stopDiscovery() async =>
      throw const BluetoothException(_unavailable);

  @override
  Future<void> pairAndConnect(String address) async =>
      throw const BluetoothException(_unavailable);

  @override
  Future<void> connect(String address) async =>
      throw const BluetoothException(_unavailable);

  @override
  Future<void> disconnect(String address) async =>
      throw const BluetoothException(_unavailable);

  @override
  Future<void> remove(String address) async =>
      throw const BluetoothException(_unavailable);

  @override
  Future<void> dispose() async {}
}
