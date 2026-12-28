// Linux charge limit: written through UPower, whose polkit rule lets the
// active session do it without a password, and read from the kernel. UPower
// only knows what it was asked itself: it reports the limit off when the
// firmware kept it on (seen on the Legion Go).

import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:launcher_hardware/src/charge_limit.dart';
import 'package:launcher_hardware/src/charge_limit_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

final _log = Logger('battery');

@immutable
class ChargeLimitReading {
  const ChargeLimitReading({required this.enabled, this.chargeTypes});

  /// UPower's own idea of the limit.
  final bool enabled;

  /// The kernel's `charge_types`, the active one in brackets
  /// (`Standard [Long_Life]`); null when the driver has none.
  final String? chargeTypes;
}

abstract interface class ChargeLimitSource {
  /// The battery whose charge can be limited, null when there is none.
  Future<ChargeLimitReading?> read();

  Future<void> write({required bool enabled});

  Future<void> close();
}

class LinuxChargeLimit implements ChargeLimitPort {
  LinuxChargeLimit({ChargeLimitSource? source, DBusHub? hub})
    : _source = source ?? UPowerChargeLimitSource(hub: hub);

  final ChargeLimitSource _source;

  @override
  Future<ChargeLimit> read() async {
    try {
      return translateChargeLimit(await _source.read());
    } on Object catch (e) {
      _log.warning('charge limit read failed', e);
      return ChargeLimit.unsupported;
    }
  }

  @override
  Future<void> setEnabled({required bool enabled}) async {
    try {
      await _source.write(enabled: enabled);
    } on Object catch (e) {
      _log.warning('charge limit write failed', e);
      throw const ChargeLimitException('Could not change the charge limit');
    }
    final applied = await read();
    _log.info('charge limit: asked $enabled, now ${applied.name}');
    if (applied != (enabled ? ChargeLimit.on : ChargeLimit.off)) {
      throw const ChargeLimitException('Could not change the charge limit');
    }
  }

  @override
  Future<void> dispose() async {
    try {
      await _source.close();
    } on Object catch (e) {
      _log.warning('charge limit close failed', e);
    }
  }
}

final _activeType = RegExp(r'\[([^\]]+)\]');

ChargeLimit translateChargeLimit(ChargeLimitReading? reading) {
  if (reading == null) return ChargeLimit.unsupported;
  final active = _activeType.firstMatch(reading.chargeTypes ?? '')?.group(1);
  final limited = active == null ? reading.enabled : active == 'Long_Life';
  return limited ? ChargeLimit.on : ChargeLimit.off;
}

class UPowerChargeLimitSource implements ChargeLimitSource {
  UPowerChargeLimitSource({DBusHub? hub}) : _hub = hub;

  static const _name = 'org.freedesktop.UPower';
  static const _device = 'org.freedesktop.UPower.Device';
  static const _timeout = Duration(seconds: 5);

  final DBusHub? _hub;
  DBusClient? _client;

  DBusRemoteObject _object(DBusObjectPath path) {
    final hub = _hub;
    final client = hub != null
        ? (hub.system ?? (throw StateError('System D-Bus unavailable')))
        : (_client ??= DBusClient.system());
    return DBusRemoteObject(client, name: _name, path: path);
  }

  /// The first device that supports a limit. `DisplayDevice` never does.
  Future<(DBusRemoteObject, Map<String, DBusValue>)?> _battery() async {
    final reply = await _object(DBusObjectPath('/org/freedesktop/UPower'))
        .callMethod(
          _name,
          'EnumerateDevices',
          const [],
          replySignature: DBusSignature('ao'),
        )
        .timeout(_timeout);
    for (final path in reply.returnValues.single.asObjectPathArray()) {
      final object = _object(path);
      final properties = await object
          .getAllProperties(_device)
          .timeout(_timeout);
      if (properties['ChargeThresholdSupported']?.toNative() == true) {
        return (object, properties);
      }
    }
    return null;
  }

  @override
  Future<ChargeLimitReading?> read() async {
    final battery = await _battery();
    if (battery == null) return null;
    final (_, properties) = battery;
    return ChargeLimitReading(
      enabled: properties['ChargeThresholdEnabled']?.toNative() == true,
      chargeTypes: await _chargeTypes(properties['NativePath']?.toNative()),
    );
  }

  static Future<String?> _chargeTypes(Object? nativePath) async {
    if (nativePath is! String || nativePath.isEmpty) return null;
    final file = File(
      p.join('/sys/class/power_supply', p.basename(nativePath), 'charge_types'),
    );
    try {
      return await file.readAsString();
    } on FileSystemException {
      // Drivers with thresholds instead of charge types: UPower's word holds.
      return null;
    }
  }

  @override
  Future<void> write({required bool enabled}) async {
    final battery = await _battery();
    if (battery == null) throw StateError('no battery with a charge limit');
    await battery.$1
        .callMethod(_device, 'EnableChargeThreshold', [
          DBusBoolean(enabled),
        ], replySignature: DBusSignature(''))
        .timeout(_timeout);
  }

  @override
  Future<void> close() async {
    final client = _client;
    _client = null;
    await client?.close();
  }
}
