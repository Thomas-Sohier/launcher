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
    this.isAudio = false,
    this.batteryPercent,
  });

  final String address;
  final String name;
  final bool paired;
  final bool connected;
  final bool trusted;
  final bool isGamepad;

  /// Headphones, headset or speaker.
  final bool isAudio;
  final int? batteryPercent;

  BluetoothDevice copyWith({
    String? address,
    String? name,
    bool? paired,
    bool? connected,
    bool? trusted,
    bool? isGamepad,
    bool? isAudio,
    Object? batteryPercent = _unset,
  }) {
    return BluetoothDevice(
      address: address ?? this.address,
      name: name ?? this.name,
      paired: paired ?? this.paired,
      connected: connected ?? this.connected,
      trusted: trusted ?? this.trusted,
      isGamepad: isGamepad ?? this.isGamepad,
      isAudio: isAudio ?? this.isAudio,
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
          other.isAudio == isAudio &&
          other.batteryPercent == batteryPercent;

  @override
  int get hashCode => Object.hash(
    address,
    name,
    paired,
    connected,
    trusted,
    isGamepad,
    isAudio,
    batteryPercent,
  );

  @override
  String toString() =>
      'BluetoothDevice($name [$address], paired:$paired, connected:$connected, '
      'gamepad:$isGamepad, battery:$batteryPercent)';
}
