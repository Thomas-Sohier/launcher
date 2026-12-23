import 'package:flutter/foundation.dart';

const _unset = Object();

/// A Bluetooth device discovered or paired through the platform's stack.
@immutable
class BluetoothDevice {
  const BluetoothDevice({
    required this.address,
    required this.name,
    this.paired = false,
    this.connected = false,
    this.trusted = false,
    this.isGamepad = false,
    this.rssi,
    this.batteryPercent,
  });

  final String address;
  final String name;
  final bool paired;
  final bool connected;
  final bool trusted;
  final bool isGamepad;
  final int? rssi;
  final int? batteryPercent;

  BluetoothDevice copyWith({
    String? address,
    String? name,
    bool? paired,
    bool? connected,
    bool? trusted,
    bool? isGamepad,
    Object? rssi = _unset,
    Object? batteryPercent = _unset,
  }) {
    return BluetoothDevice(
      address: address ?? this.address,
      name: name ?? this.name,
      paired: paired ?? this.paired,
      connected: connected ?? this.connected,
      trusted: trusted ?? this.trusted,
      isGamepad: isGamepad ?? this.isGamepad,
      rssi: identical(rssi, _unset) ? this.rssi : rssi as int?,
      batteryPercent: identical(batteryPercent, _unset)
          ? this.batteryPercent
          : batteryPercent as int?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BluetoothDevice &&
          other.address == address &&
          other.name == name &&
          other.paired == paired &&
          other.connected == connected &&
          other.trusted == trusted &&
          other.isGamepad == isGamepad &&
          other.rssi == rssi &&
          other.batteryPercent == batteryPercent;

  @override
  int get hashCode => Object.hash(
    address,
    name,
    paired,
    connected,
    trusted,
    isGamepad,
    rssi,
    batteryPercent,
  );

  @override
  String toString() =>
      'BluetoothDevice($name [$address], paired:$paired, connected:$connected, '
      'gamepad:$isGamepad, rssi:$rssi, battery:$batteryPercent)';
}
