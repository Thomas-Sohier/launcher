// What the player asks of a Bluetooth device, from the Controllers page or
// from Settings: runs it and says how it went.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_port.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

final bluetoothActionsProvider = Provider<BluetoothActions>(
  BluetoothActions.new,
);

/// No action throws: a failure is a toast.
class BluetoothActions {
  BluetoothActions(this._ref);

  final Ref _ref;

  BluetoothPort get _port => _ref.read(bluetoothPortProvider);

  Future<void> powerOn() => _run(() async {
    // BlueZ cannot power an adapter the radio switch blocks; it does so by
    // itself once unblocked.
    final radios = _ref.read(connectivityProvider.notifier);
    await radios.load();
    if (_ref.read(connectivityProvider).bluetooth == false) {
      await radios.set(QuickRow.bluetooth, on: true);
    } else {
      await _port.setPowered(powered: true);
    }
  }, done: 'Bluetooth turned on');

  Future<void> toggleScan() {
    final state = _ref.read(bluetoothStateProvider);
    final scanning = state is BluetoothReady && state.scanning;
    return _run(scanning ? _port.stopDiscovery : _port.startDiscovery);
  }

  /// Disconnects a connected device, connects a paired one, pairs another.
  Future<void> activate(BluetoothDevice device) => switch (device) {
    BluetoothDevice(connected: true) => disconnect(device.address),
    BluetoothDevice(paired: true) => connect(device.address),
    _ => pair(device.address),
  };

  Future<void> pair(String address) => _run(
    () => _port.pairAndConnect(address),
    done: 'Device paired and connected',
  );

  Future<void> connect(String address) =>
      _run(() => _port.connect(address), done: 'Device connected');

  Future<void> disconnect(String address) =>
      _run(() => _port.disconnect(address), done: 'Device disconnected');

  Future<void> forget(String address) =>
      _run(() => _port.remove(address), done: 'Device forgotten');

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    final strings = _ref.read(stringsProvider);
    final toasts = _ref.read(toastProvider.notifier);
    try {
      await action();
      if (done != null) toasts.show(strings.text(done));
    } on BluetoothException catch (e) {
      Log.bluetooth.warning('Bluetooth action failed', e);
      toasts.error(strings.text(e.messageKey));
    } on ConnectivityException catch (e) {
      toasts.error(strings.text(e.message));
    } on Object catch (e) {
      Log.bluetooth.warning('Bluetooth action failed', e);
      toasts.error(strings.text('Bluetooth error'));
    }
  }
}
