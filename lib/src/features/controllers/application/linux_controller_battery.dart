// Linux controller batteries, from `/sys/class/power_supply`.
//
// Wireless controller drivers (xpadneo, hid-microsoft, hid-playstation,
// hid-nintendo, hid-steam…) register a power supply with `scope` = `Device`,
// which tells them from the laptop's own battery. The supply's `device` is the
// HID device; its `input/input*` children say whether it is a gamepad
// (`BTN_GAMEPAD` or `BTN_JOYSTICK` in `capabilities/key`), so a wireless
// keyboard or mouse battery is left out.
//
// The kernel's `power_supply` uevents (a controller connected or gone, a
// driver reporting a new charge) trigger a new reading; while a battery is
// shown, a slow poll covers drivers that do not report every change.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:launcher_linux_ffi/netlink.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/shared/async/state_watch.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// How often a shown battery is read again; nothing is polled without one.
const controllerBatteryPollInterval = Duration(seconds: 30);

/// Polling when uevents are unavailable: a controller switched on shows
/// within it.
const controllerBatteryFallbackPollInterval = Duration(seconds: 15);

class LinuxControllerBattery implements ControllerBatteryPort {
  /// [root] replaces `/` and [changes] the kernel notifications, so tests
  /// read a fake tree.
  LinuxControllerBattery({String root = '/', Stream<void> Function()? changes})
    : _root = root,
      _changes = changes ?? (() => KernelEvents.deviceChanges('power_supply'));

  final String _root;
  final Stream<void> Function() _changes;

  static const _btnJoystick = 0x120;
  static const _btnGamepad = 0x130;

  @override
  Stream<List<ControllerBattery>> watch({bool periodic = true}) => watchState(
    read: batteries,
    changes: _changes(),
    pollEvery: (batteries) =>
        !periodic || batteries.isEmpty ? null : controllerBatteryPollInterval,
    fallback: periodic ? controllerBatteryFallbackPollInterval : null,
    equals: listEquals,
    name: 'LinuxControllerBattery',
    logger: Log.battery,
  );

  /// One reading. Never throws: an unreadable device is left out.
  Future<List<ControllerBattery>> batteries() async {
    final directory = Directory(p.join(_root, 'sys', 'class', 'power_supply'));
    final List<String> supplies;
    try {
      supplies = await directory.list().map((e) => e.path).toList();
    } on FileSystemException {
      return const [];
    }
    supplies.sort();
    final batteries = <ControllerBattery>[];
    for (final supply in supplies) {
      try {
        final battery = await _battery(supply);
        if (battery != null) batteries.add(battery);
      } on FileSystemException {
        // Unplugged while being read: simply not shown this time.
      }
    }
    return batteries;
  }

  Future<ControllerBattery?> _battery(String supply) async {
    if (await _read(p.join(supply, 'type')) != 'Battery') return null;
    if (await _read(p.join(supply, 'scope')) != 'Device') return null;
    if (await _read(p.join(supply, 'present')) == '0') return null;

    final inputs = await _inputs(supply);
    final inputNode = await _eventNode(inputs);
    final keys = [
      for (final input in inputs)
        await _read(p.join(input, 'capabilities', 'key')),
    ].nonNulls;
    // No input node to look at: keep it, a kiosk's wireless peripheral is
    // most likely its controller.
    if (keys.isNotEmpty &&
        !keys.any(
          (bits) => _hasBit(bits, _btnGamepad) || _hasBit(bits, _btnJoystick),
        )) {
      return null;
    }

    final model = await _read(p.join(supply, 'model_name'));
    final inputName = inputs.isEmpty
        ? null
        : await _read(p.join(inputs.first, 'name'));
    final name = [
      model,
      inputName,
      supply.split('/').last,
    ].firstWhere((n) => n != null && n.isNotEmpty)!;

    final capacity = int.tryParse(
      await _read(p.join(supply, 'capacity')) ?? '',
    );
    final level = switch (await _read(p.join(supply, 'capacity_level'))) {
      'Critical' => BatteryLevel.critical,
      'Low' => BatteryLevel.low,
      'Normal' => BatteryLevel.normal,
      'High' => BatteryLevel.high,
      'Full' => BatteryLevel.full,
      _ => null,
    };
    final status = await _read(p.join(supply, 'status'));
    return ControllerBattery(
      name: name,
      percent: capacity?.clamp(0, 100),
      level: capacity == null ? (level ?? BatteryLevel.unknown) : null,
      charging: status == 'Charging',
      inputNode: inputNode,
    );
  }

  /// The first `event*` node the supply's HID device exports, the same name
  /// the input layer sees in a device path.
  Future<String?> _eventNode(List<String> inputs) async {
    for (final input in inputs) {
      final directory = Directory(p.join(input, 'event'));
      if (!await directory.exists()) continue;
      final nodes = await directory.list().map((e) => e.path).toList()
        ..sort();
      for (final node in nodes) {
        final name = node.split('/').last;
        if (name.startsWith('event')) return name;
      }
    }
    return null;
  }

  Future<List<String>> _inputs(String supply) async {
    final directory = Directory(p.join(supply, 'device', 'input'));
    if (!await directory.exists()) return const [];
    final inputs = await directory.list().map((e) => e.path).toList();
    return inputs..sort();
  }

  Future<String?> _read(String path) async {
    final file = File(path);
    if (!await file.exists()) return null;
    return (await file.readAsString()).trim();
  }

  /// Bit [bit] of a sysfs bitmap: space-separated hex words of 64 bits, most
  /// significant word first.
  static bool _hasBit(String bitmap, int bit) {
    final words = bitmap.trim().split(RegExp(r'\s+'));
    final index = words.length - 1 - bit ~/ 64;
    if (index < 0) return false;
    final word = words[index].padLeft(16, '0');
    final within = bit % 64;
    final nibble = int.tryParse(word[15 - within ~/ 4], radix: 16) ?? 0;
    return nibble & (1 << within % 4) != 0;
  }
}
