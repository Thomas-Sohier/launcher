// Bluetooth controller discovery and pairing, Riverpod-wrapped.
//
// This is the *only* place that chooses the platform Bluetooth backend.
// `test/flutter_test_config.dart` swaps [createBluetoothPort] so tests never
// touch a real D-Bus connection.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/providers/dbus_providers.dart';
import 'package:switch_launcher/src/providers/stream_notifier.dart';

BluetoothPort platformBluetooth({DBusHub? hub}) {
  if (Platform.isLinux) {
    return LinuxBluetooth(source: DBusBluezSource(hub: hub));
  }
  return const UnsupportedBluetooth();
}

/// Factory of the default backend. Overridden in `test/flutter_test_config.dart`.
BluetoothPort Function() createBluetoothPort = platformBluetooth;

final bluetoothPortProvider = Provider<BluetoothPort>((ref) {
  final port = identical(createBluetoothPort, platformBluetooth)
      ? platformBluetooth(hub: ref.watch(dbusHubProvider))
      : createBluetoothPort();
  ref.onDispose(() {
    unawaited(port.dispose());
  });
  return port;
});

final bluetoothStateProvider =
    NotifierProvider.autoDispose<BluetoothStateNotifier, BluetoothState>(
      BluetoothStateNotifier.new,
    );

class BluetoothStateNotifier extends StreamFollowingNotifier<BluetoothState> {
  @override
  Stream<BluetoothState> Function() get source =>
      ref.watch(bluetoothPortProvider).watch;

  @override
  BluetoothState get initial => const BluetoothUnavailable();
}
