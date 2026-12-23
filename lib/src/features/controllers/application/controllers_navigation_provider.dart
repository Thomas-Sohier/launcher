import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

/// A focusable entry on the Controllers & Bluetooth page.
@immutable
sealed class ControllersItem {
  const ControllersItem();
}

/// A connected controller exposed by the input subsystem.
@immutable
final class ConnectedControllerItem extends ControllersItem {
  const ConnectedControllerItem(this.device, {this.bluetooth});

  final InputDeviceInfo device;

  /// Matching connected Bluetooth device, when known, so the card can offer
  /// quick Disconnect / Forget actions.
  final BluetoothDevice? bluetooth;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectedControllerItem &&
          other.device == device &&
          other.bluetooth == bluetooth;

  @override
  int get hashCode => Object.hash(ConnectedControllerItem, device, bluetooth);
}

/// Primary Bluetooth action tile ("Turn on Bluetooth" / "Search" / "Stop").
@immutable
final class BluetoothActionItem extends ControllersItem {
  const BluetoothActionItem();

  @override
  bool operator ==(Object other) => other is BluetoothActionItem;

  @override
  int get hashCode => (BluetoothActionItem).hashCode;
}

/// A paired or discovered Bluetooth device card.
@immutable
final class BluetoothDeviceItem extends ControllersItem {
  const BluetoothDeviceItem(this.device);

  final BluetoothDevice device;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BluetoothDeviceItem && other.device == device;

  @override
  int get hashCode => Object.hash(BluetoothDeviceItem, device);
}

/// Builds the flat, predictable focus list for the Controllers & Bluetooth page.
List<ControllersItem> buildControllersItems({
  required List<InputDeviceInfo> devices,
  required BluetoothState bluetooth,
}) {
  final items = <ControllersItem>[];
  final btDevices = switch (bluetooth) {
    BluetoothReady(:final devices) => devices,
    _ => const <BluetoothDevice>[],
  };
  final matchedAddresses = <String>{};

  for (final device in devices) {
    BluetoothDevice? matched;
    final lowerName = device.name.trim().toLowerCase();
    for (final bt in btDevices) {
      if (!bt.connected || matchedAddresses.contains(bt.address)) continue;
      if (lowerName.isNotEmpty && bt.name.trim().toLowerCase() == lowerName) {
        matched = bt;
        matchedAddresses.add(bt.address);
        break;
      }
    }
    items.add(ConnectedControllerItem(device, bluetooth: matched));
  }

  switch (bluetooth) {
    case BluetoothPoweredOff():
      items.add(const BluetoothActionItem());
    case BluetoothReady(:final devices):
      items.add(const BluetoothActionItem());
      for (final bt in devices) {
        if (matchedAddresses.contains(bt.address)) continue;
        items.add(BluetoothDeviceItem(bt));
      }
    case BluetoothUnavailable():
    case BluetoothError():
      break;
  }

  return List<ControllersItem>.unmodifiable(items);
}

@immutable
class ControllersNavigationState {
  const ControllersNavigationState({this.selectedIndex = 0});

  final int selectedIndex;

  ControllersNavigationState copyWith({int? selectedIndex}) =>
      ControllersNavigationState(
        selectedIndex: selectedIndex ?? this.selectedIndex,
      );

  @override
  bool operator ==(Object other) =>
      other is ControllersNavigationState &&
      other.selectedIndex == selectedIndex;

  @override
  int get hashCode => selectedIndex.hashCode;
}

final controllersDevicesProvider = Provider<List<InputDeviceInfo>>(
  (ref) => ref.watch(connectedGamepadsProvider),
);

final controllersItemsProvider = Provider<List<ControllersItem>>((ref) {
  final devices = ref.watch(controllersDevicesProvider);
  final bluetooth = ref.watch(bluetoothStateProvider);
  return buildControllersItems(devices: devices, bluetooth: bluetooth);
});

final controllersNavigationProvider =
    NotifierProvider<ControllersNavigationNotifier, ControllersNavigationState>(
      ControllersNavigationNotifier.new,
    );

/// Local navigation cursor across connected controllers and Bluetooth entries.
class ControllersNavigationNotifier
    extends Notifier<ControllersNavigationState> {
  @override
  ControllersNavigationState build() {
    ref.listen(controllersItemsProvider, (_, next) => _clamp(next));
    return const ControllersNavigationState();
  }

  List<ControllersItem> get _items => ref.read(controllersItemsProvider);

  void _clamp(List<ControllersItem> items) {
    if (items.isEmpty) {
      if (state.selectedIndex != 0) state = state.copyWith(selectedIndex: 0);
      return;
    }
    if (state.selectedIndex >= items.length) {
      state = state.copyWith(selectedIndex: items.length - 1);
    }
  }

  bool up() {
    if (state.selectedIndex <= 0) return false;
    state = state.copyWith(selectedIndex: state.selectedIndex - 1);
    return true;
  }

  bool down() {
    if (state.selectedIndex >= _items.length - 1) return false;
    state = state.copyWith(selectedIndex: state.selectedIndex + 1);
    return true;
  }

  void select(int index) {
    if (index >= 0 && index < _items.length) {
      state = state.copyWith(selectedIndex: index);
    }
  }

  ControllersItem? currentItem() {
    final items = _items;
    if (items.isEmpty || state.selectedIndex < 0) return null;
    if (state.selectedIndex >= items.length) return items.last;
    return items[state.selectedIndex];
  }
}
