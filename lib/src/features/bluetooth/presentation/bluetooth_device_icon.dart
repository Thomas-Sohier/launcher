// The icon of a Bluetooth device, the same wherever it is listed.

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';

/// A controller, an audio device, anything else.
IconData bluetoothDeviceIcon(BluetoothDevice device) => device.isGamepad
    ? LucideIcons.gamepad2
    : device.isAudio
    ? LucideIcons.headphones
    : LucideIcons.bluetooth;
