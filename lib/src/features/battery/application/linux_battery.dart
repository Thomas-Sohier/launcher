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

/// One upstream shared by every [watch]: one read per change, the last value
/// replayed to a new listener, closed when nobody listens.
class LinuxBattery implements BatteryPort {
  LinuxBattery({UPowerSource? source}) : _source = source ?? DBusUPowerSource();

  final UPowerSource _source;
  final _listeners = <MultiStreamController<BatteryStatus?>>{};
  StreamSubscription<void>? _changes;
  StreamSubscription<BatteryStatus?>? _readings;

  /// Null until the first read of the current upstream.
  ({BatteryStatus? status})? _last;
  bool _disposed = false;

  @override
  Stream<BatteryStatus?> watch() => Stream.multi((listener) {
    if (_disposed) {
      unawaited(listener.close());
      return;
    }
    _listeners.add(listener);
    listener.onCancel = () {
      _listeners.remove(listener);
      if (_listeners.isEmpty) _stop();
    };
    if (_last case final last?) listener.add(last.status);
    if (_readings == null) _start();
  });

  void _start() {
    final triggers = StreamController<void>()..add(null);
    // Subscribed before the first read, so no change is missed.
    _changes = _source.changes.listen(
      triggers.add,
      onError: (Object e) {
        // Bus gone: keep the last value.
        Log.battery.warning('UPower change stream ended', e);
        unawaited(triggers.close());
      },
      onDone: triggers.close,
      cancelOnError: true,
    );
    _readings = triggers.stream
        .asyncMap((_) => _load())
        .listen(_emit, onDone: _finish);
  }

  Future<BatteryStatus?> _load() async {
    try {
      return translateUPower(await _source.read());
    } on Object catch (e) {
      Log.battery.warning('UPower read failed', e);
      return null;
    }
  }

  void _emit(BatteryStatus? status) {
    final last = _last;
    if (last != null && last.status == status) return;
    if (last == null) {
      Log.battery.info('battery: $status');
    } else {
      Log.battery.fine('battery: $status');
    }
    _last = (status: status);
    for (final listener in _listeners.toList()) {
      listener.add(status);
    }
  }

  void _stop() {
    unawaited(_changes?.cancel());
    unawaited(_readings?.cancel());
    _changes = null;
    _readings = null;
    _last = null;
  }

  void _finish() {
    final listeners = _listeners.toList();
    _listeners.clear();
    _stop();
    for (final listener in listeners) {
      unawaited(listener.close());
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _finish();
    try {
      await _source.close();
    } on Object catch (e) {
      Log.battery.warning('UPower close failed', e);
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
  final energyFull = p['EnergyFull'];
  return BatteryStatus(
    percent: pct.round().clamp(0, 100),
    charge: charge,
    remaining: secs is int && secs > 0 ? Duration(seconds: secs) : null,
    powerWatts: watts,
    fullWattHours: energyFull is num && energyFull > 0
        ? energyFull.toDouble()
        : null,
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
