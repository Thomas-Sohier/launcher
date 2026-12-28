// The icon of a Bluetooth device, the same wherever it is listed.

import 'package:flutter/widgets.dart';
import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_ui/launcher_ui.dart';

/// A controller, an audio device, anything else.
IconData bluetoothDeviceIcon(BluetoothDevice device) => device.isGamepad
    ? LucideIcons.gamepad2
    : device.isAudio
    ? LucideIcons.headphones
    : LucideIcons.bluetooth;
