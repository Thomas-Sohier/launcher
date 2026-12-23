// Linux battery through UPower's DisplayDevice (system D-Bus), event-driven.
// The D-Bus side is a [UPowerSource]; translation to [BatteryStatus] is pure
// and testable from any machine.

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Properties of `org.freedesktop.UPower.Device`, as plain Dart values.
/// `read` returns null when UPower is unreachable.
abstract interface class UPowerSource {
  Future<Map<String, Object?>?> read();

  /// Fires when any property changed; the caller re-reads.
  Stream<void> get changes;

  Future<void> close();
}

class LinuxBattery implements BatteryPort {
  LinuxBattery({UPowerSource? source}) : _source = source ?? DBusUPowerSource();

  final UPowerSource _source;

  @override
  Future<void> dispose() async {
    try {
      await _source.close();
    } on Object catch (e) {
      Log.battery.warning('UPower close failed', e);
    }
  }

  @override
  Stream<BatteryStatus?> watch() async* {
    BatteryStatus? last;
    Future<BatteryStatus?> load() async {
      try {
        return translateUPower(await _source.read());
      } on Object catch (e) {
        Log.battery.warning('UPower read failed', e);
        return null;
      }
    }

    final initial = await load();
    last = initial;
    Log.battery.info('battery: $initial');
    yield initial;
    try {
      await for (final _ in _source.changes) {
        final next = await load();
        if (next == last) continue;
        last = next;
        Log.battery.fine('battery: $next');
        yield next;
      }
    } on Object catch (e) {
      // Bus gone: keep the last value.
      Log.battery.warning('UPower change stream ended', e);
    }
  }
}

/// UPower properties → status; null when there is no battery.
BatteryStatus? translateUPower(Map<String, Object?>? p) {
  if (p == null) return null;
  if (p['IsPresent'] != true) return null;
  final type = p['Type'];
  if (type is int && type != 2) return null;
  final pct = p['Percentage'];
  if (pct is! num) return null;
  final state = p['State'] is int ? p['State'] as int : 0;
  final charge = switch (state) {
    1 || 5 => BatteryCharge.charging,
    4 => BatteryCharge.full,
    _ => BatteryCharge.discharging,
  };
  final secs =
      p[charge == BatteryCharge.charging ? 'TimeToFull' : 'TimeToEmpty'];
  final energyRate = p['EnergyRate'];
  final watts = energyRate is num && energyRate > 0
      ? energyRate.toDouble()
      : null;
  return BatteryStatus(
    percent: pct.round().clamp(0, 100),
    charge: charge,
    remaining: secs is int && secs > 0 ? Duration(seconds: secs) : null,
    powerWatts: watts,
  );
}

class DBusUPowerSource implements UPowerSource {
  static const _iface = 'org.freedesktop.UPower.Device';
  DBusClient? _client;
  DBusRemoteObject? _object;

  DBusRemoteObject get _obj => _object ??= DBusRemoteObject(
    _client ??= DBusClient.system(),
    name: 'org.freedesktop.UPower',
    path: DBusObjectPath('/org/freedesktop/UPower/devices/DisplayDevice'),
  );

  @override
  Future<Map<String, Object?>?> read() async {
    final all = await _obj.getAllProperties(_iface);
    return {for (final e in all.entries) e.key: e.value.toNative()};
  }

  @override
  Stream<void> get changes =>
      _obj.propertiesChanged.where((s) => s.propertiesInterface == _iface);

  @override
  Future<void> close() async {
    final client = _client;
    _client = null;
    _object = null;
    await client?.close();
  }
}
