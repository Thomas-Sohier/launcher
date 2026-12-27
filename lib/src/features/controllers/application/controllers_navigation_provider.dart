import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/controllers/application/legion_go_battery_parser.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/models/detected_controllers.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/navigation/kept_place.dart';

/// Role of a companion input node attached to a parent controller (e.g.
/// DualSense exposes separate Motion Sensors, Touchpad and Headset Jack nodes).
enum ControllerChildRole { motionSensors, touchpad, audio, keyboard, mouse }

/// A secondary input node grouped under its parent controller in the tree view.
@immutable
class ControllerChildDevice {
  const ControllerChildDevice({
    required this.device,
    required this.role,
    required this.label,
  });

  final InputDeviceInfo device;
  final ControllerChildRole role;
  final String label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ControllerChildDevice &&
          other.device == device &&
          other.role == role &&
          other.label == label;

  @override
  int get hashCode => Object.hash(device, role, label);
}

const _childSuffixes =
    <(String suffix, ControllerChildRole role, String label)>[
      (' motion sensors', ControllerChildRole.motionSensors, 'Motion sensors'),
      (' touchpad', ControllerChildRole.touchpad, 'Touchpad'),
      (' headset jack', ControllerChildRole.audio, 'Audio'),
      (' keyboard', ControllerChildRole.keyboard, 'Keyboard'),
      (' mouse', ControllerChildRole.mouse, 'Mouse'),
      (' imu', ControllerChildRole.motionSensors, 'Motion sensors'),
      (' gyro', ControllerChildRole.motionSensors, 'Motion sensors'),
    ];

/// Returns `(role, label, parentPrefix)` if [name] looks like a companion
/// sub-device of a controller (such as DualSense Motion Sensors / Touchpad).
(ControllerChildRole, String, String)? matchControllerChild(String name) {
  final trimmed = name.trim();
  final lower = trimmed.toLowerCase();
  for (final (suffix, role, label) in _childSuffixes) {
    if (lower.endsWith(suffix) && trimmed.length > suffix.length) {
      final prefix = trimmed
          .substring(0, trimmed.length - suffix.length)
          .trim();
      return (role, label, prefix);
    }
  }
  return null;
}

/// A focusable entry on the Controllers & Bluetooth page.
@immutable
sealed class ControllersItem {
  const ControllersItem();

  /// Whether [other] is the same entry, whatever changed in it since: signal,
  /// battery, or a paired device that became a connected controller.
  bool isSameEntry(ControllersItem other) => switch ((this, other)) {
    (BluetoothActionItem(), BluetoothActionItem()) => true,
    (
      ConnectedControllerItem(device: final a),
      ConnectedControllerItem(device: final b),
    ) =>
      a.eventPath == b.eventPath,
    _ => _address != null && _address == other._address,
  };

  String? get _address => switch (this) {
    ConnectedControllerItem(:final bluetooth) => bluetooth?.address,
    BluetoothDeviceItem(:final device) => device.address,
    BluetoothActionItem() => null,
  };
}

/// A connected controller exposed by the input subsystem, with any companion
/// input nodes (motion sensors, touchpad, audio…) and detachable controller
/// halves grouped underneath.
@immutable
final class ConnectedControllerItem extends ControllersItem {
  const ConnectedControllerItem(
    this.device, {
    this.bluetooth,
    this.children = const [],
    this.detachableBatteries = const [],
  });

  final InputDeviceInfo device;

  /// Matching connected Bluetooth device, when known, so the card can offer
  /// quick Disconnect / Forget actions.
  final BluetoothDevice? bluetooth;

  /// Companion input nodes grouped under this controller in the tree view.
  final List<ControllerChildDevice> children;

  /// Detachable left/right controller batteries grouped under a built-in
  /// controller (e.g. Legion Go Joy-Cons).
  final List<ControllerBattery> detachableBatteries;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectedControllerItem &&
          other.device == device &&
          other.bluetooth == bluetooth &&
          listEquals(other.children, children) &&
          listEquals(other.detachableBatteries, detachableBatteries);

  @override
  int get hashCode => Object.hash(
    ConnectedControllerItem,
    device,
    bluetooth,
    Object.hashAll(children),
    Object.hashAll(detachableBatteries),
  );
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

bool _isDetachableBattery(ControllerBattery battery) =>
    battery.name == legionGoLeftControllerName ||
    battery.name == legionGoRightControllerName;

/// Builds the flat, predictable focus list for the Controllers & Bluetooth page.
/// A connected Bluetooth controller is in both columns: as a controller, then
/// among the devices.
List<ControllersItem> buildControllersItems({
  required List<InputDeviceInfo> devices,
  required BluetoothState bluetooth,
  List<ControllerBattery> unmatchedBatteries = const [],
}) {
  final items = <ControllersItem>[];
  final btDevices = switch (bluetooth) {
    BluetoothReady(:final devices) => devices,
    _ => const <BluetoothDevice>[],
  };
  final matchedAddresses = <String>{};

  final parents = <InputDeviceInfo>[];
  final pendingChildren =
      <(InputDeviceInfo, ControllerChildRole, String, String)>[];
  for (final device in devices) {
    final matchedChild = matchControllerChild(device.name);
    if (matchedChild != null) {
      pendingChildren.add((
        device,
        matchedChild.$1,
        matchedChild.$2,
        matchedChild.$3.toLowerCase(),
      ));
    } else {
      parents.add(device);
    }
  }

  final childrenByParent = <int, List<ControllerChildDevice>>{};
  for (final (child, role, label, prefix) in pendingChildren) {
    final parentIdx = parents.indexWhere(
      (p) => p.name.trim().toLowerCase() == prefix,
    );
    if (parentIdx >= 0) {
      (childrenByParent[parentIdx] ??= []).add(
        ControllerChildDevice(device: child, role: role, label: label),
      );
    } else {
      // Orphan companion node (parent not listed): keep it visible.
      parents.add(child);
    }
  }

  final detachableBatteries = [
    for (final b in unmatchedBatteries)
      if (_isDetachableBattery(b)) b,
  ];
  final builtinIndex = parents.indexWhere(
    (p) => p.origin == InputDeviceOrigin.builtin,
  );

  for (var i = 0; i < parents.length; i++) {
    final device = parents[i];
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
    final children = childrenByParent[i];
    final attachedDetachable =
        i == builtinIndex && detachableBatteries.isNotEmpty
        ? List<ControllerBattery>.unmodifiable(detachableBatteries)
        : const <ControllerBattery>[];
    items.add(
      ConnectedControllerItem(
        device,
        bluetooth: matched,
        children: children == null ? const [] : List.unmodifiable(children),
        detachableBatteries: attachedDetachable,
      ),
    );
  }

  switch (bluetooth) {
    case BluetoothPoweredOff():
      items.add(const BluetoothActionItem());
    case BluetoothReady(:final devices):
      items.add(const BluetoothActionItem());
      for (final bt in devices) {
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
  const ControllersNavigationState({
    this.selectedIndex = 0,
    this.sideBySide = false,
  });

  final int selectedIndex;

  /// The controllers and Bluetooth are two columns next to each other, not one
  /// under the other.
  final bool sideBySide;

  ControllersNavigationState copyWith({int? selectedIndex, bool? sideBySide}) =>
      ControllersNavigationState(
        selectedIndex: selectedIndex ?? this.selectedIndex,
        sideBySide: sideBySide ?? this.sideBySide,
      );

  @override
  bool operator ==(Object other) =>
      other is ControllersNavigationState &&
      other.selectedIndex == selectedIndex &&
      other.sideBySide == sideBySide;

  @override
  int get hashCode => Object.hash(selectedIndex, sideBySide);
}

final controllersDevicesProvider = Provider<List<InputDeviceInfo>>(
  (ref) => ref.watch(connectedGamepadsProvider),
);

final detectedControllersProvider = Provider.autoDispose<DetectedControllers>(
  (ref) => DetectedControllers(
    devices: ref.watch(controllersDevicesProvider),
    batteries: ref.watch(controllerBatteriesByDeviceProvider),
    unmatchedBatteries: ref.watch(unmatchedControllerBatteriesProvider),
  ),
);

final controllersItemsProvider = Provider<List<ControllersItem>>((ref) {
  final devices = ref.watch(controllersDevicesProvider);
  final bluetooth = ref.watch(bluetoothStateProvider);
  final unmatchedBatteries = ref.watch(unmatchedControllerBatteriesProvider);
  return buildControllersItems(
    devices: devices,
    bluetooth: bluetooth,
    unmatchedBatteries: unmatchedBatteries,
  );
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
    ref.listen(controllersItemsProvider, _follow);
    return const ControllersNavigationState();
  }

  List<ControllersItem> get _items => ref.read(controllersItemsProvider);

  /// Keeps the cursor on the same entry when the list changes: a device that
  /// appears or connects moves the others, and A must not reach another one. An entry
  /// that is gone leaves the cursor at its place.
  void _follow(List<ControllersItem>? previous, List<ControllersItem> next) {
    final index = state.selectedIndex;
    final selected = previous?.elementAtOrNull(index);
    // Same column first: a connected Bluetooth controller is in both.
    var moved = selected == null
        ? -1
        : next.indexWhere(
            (item) =>
                item.runtimeType == selected.runtimeType &&
                selected.isSameEntry(item),
          );
    if (moved < 0 && selected != null) {
      moved = next.indexWhere(selected.isSameEntry);
    }
    final target = moved >= 0
        ? moved
        : math.min(index, math.max(0, next.length - 1));
    if (target != index) state = state.copyWith(selectedIndex: target);
  }

  /// Published by the page, the only one to know its width. Idempotent.
  void setSideBySide({required bool value}) {
    if (value != state.sideBySide) state = state.copyWith(sideBySide: value);
  }

  bool up() => _step(-1);

  bool down() => _step(1);

  /// One entry up or down; two columns are not walked as one list.
  bool _step(int direction) {
    final items = _items;
    final index = state.selectedIndex;
    final next = index + direction;
    if (next < 0 || next >= items.length) return false;
    if (state.sideBySide &&
        _isController(items[next]) != _isController(items[index])) {
      return false;
    }
    state = state.copyWith(selectedIndex: next);
    return true;
  }

  final _crossed = KeptPlace();

  /// To [index] of the other column, or where the cursor just came from: the
  /// columns have neither the same length nor the same heights.
  void _cross(int index) {
    final from = state.selectedIndex;
    state = state.copyWith(selectedIndex: _crossed.of(state, index));
    _crossed.keep(state, from);
  }

  /// From Bluetooth to the controller at the same height.
  bool left() {
    final items = _items;
    final index = state.selectedIndex;
    if (!state.sideBySide || index >= items.length) return false;
    final controllers = items.where(_isController).length;
    if (index < controllers || controllers == 0) return false;
    // The button is above the devices, level with the title of the column.
    final line = math.max(0, index - controllers - 1);
    _cross(math.min(line, controllers - 1));
    return true;
  }

  /// From a controller to the device at the same height, or to the Bluetooth
  /// button when there is none.
  bool right() {
    final items = _items;
    final index = state.selectedIndex;
    if (!state.sideBySide) return false;
    final controllers = items.where(_isController).length;
    if (index >= controllers || controllers == items.length) return false;
    _cross(math.min(controllers + 1 + index, items.length - 1));
    return true;
  }

  /// The controllers come first in the list, then the Bluetooth button and
  /// its devices.
  static bool _isController(ControllersItem item) =>
      item is ConnectedControllerItem;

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
