// Sources D-Bus réelles du menu rapide. Jamais construites par les tests
// (socket AF_UNIX réel = écran bleu Windows) : le port reçoit des factices.

import 'package:dbus/dbus.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/features/quick_menu/application/cpu_control_source.dart';
import 'package:switch_launcher/src/features/quick_menu/application/steamos_manager_source.dart';

const _manager = 'com.steampowered.SteamOSManager1';
const _managerPath = '/com/steampowered/SteamOSManager1';
const _profileIface = 'com.steampowered.SteamOSManager1.PerformanceProfile1';
const _gpuIface = 'com.steampowered.SteamOSManager1.GpuPerformanceLevel1';
const _tdpIface = 'com.steampowered.SteamOSManager1.TdpLimit1';
const _cpuBoostIface = 'com.steampowered.SteamOSManager1.CpuBoost1';

const _powerStation = 'org.shadowblip.PowerStation';
const _powerStationCpuPath = '/org/shadowblip/Performance/CPU';
const _cpuIface = 'org.shadowblip.CPU';

class DBusSteamOsManager implements SteamOsManagerSource {
  DBusSteamOsManager({DBusHub? hub}) : _hub = hub;

  final DBusHub? _hub;
  DBusClient? _client;
  DBusRemoteObject get _obj {
    final hub = _hub;
    final client = hub != null
        ? (hub.session ?? (throw StateError('Session D-Bus unavailable')))
        : (_client ??= DBusClient.session());
    return DBusRemoteObject(
      client,
      name: _manager,
      path: DBusObjectPath(_managerPath),
    );
  }

  @override
  Future<List<String>> availableProfiles() async => (await _obj.getProperty(
    _profileIface,
    'AvailablePerformanceProfiles',
  )).asStringArray().toList();

  @override
  Future<String?> profile() async =>
      (await _obj.getProperty(_profileIface, 'PerformanceProfile')).asString();

  @override
  Future<void> setProfile(String id) =>
      _obj.setProperty(_profileIface, 'PerformanceProfile', DBusString(id));

  @override
  Future<({int min, int max, int current})?> tdp() async {
    try {
      final o = _obj;
      final min = (await o.getProperty(_tdpIface, 'TdpLimitMin')).asUint32();
      final max = (await o.getProperty(_tdpIface, 'TdpLimitMax')).asUint32();
      final cur = (await o.getProperty(_tdpIface, 'TdpLimit')).asUint32();
      return (min: min, max: max, current: cur);
    } on DBusMethodResponseException {
      // Interface absente hors profil `custom`.
      return null;
    }
  }

  @override
  Future<void> setTdp(int watts) =>
      _obj.setProperty(_tdpIface, 'TdpLimit', DBusUint32(watts));

  @override
  Future<GpuClockInfo?> gpuClock() async {
    try {
      final o = _obj;
      final levels = (await o.getProperty(
        _gpuIface,
        'AvailableGpuPerformanceLevels',
      )).asStringArray();
      if (!levels.contains('manual')) return null;
      final min = (await o.getProperty(
        _gpuIface,
        'ManualGpuClockMin',
      )).asUint32();
      final max = (await o.getProperty(
        _gpuIface,
        'ManualGpuClockMax',
      )).asUint32();
      final cur = (await o.getProperty(_gpuIface, 'ManualGpuClock')).asUint32();
      final level = (await o.getProperty(
        _gpuIface,
        'GpuPerformanceLevel',
      )).asString();
      return GpuClockInfo(
        min: min,
        max: max,
        current: cur,
        manual: level == 'manual',
      );
    } on DBusMethodResponseException {
      return null;
    }
  }

  @override
  Future<void> setGpuClock(int mhz) async {
    final o = _obj;
    var wasManual = false;
    try {
      wasManual =
          (await o.getProperty(_gpuIface, 'GpuPerformanceLevel')).asString() ==
          'manual';
    } on DBusMethodResponseException {
      // Best effort: assume auto so we roll back if writing the clock fails.
    }
    if (!wasManual) {
      await o.setProperty(
        _gpuIface,
        'GpuPerformanceLevel',
        const DBusString('manual'),
      );
    }
    try {
      await o.setProperty(_gpuIface, 'ManualGpuClock', DBusUint32(mhz));
    } catch (_) {
      if (!wasManual) {
        try {
          await o.setProperty(
            _gpuIface,
            'GpuPerformanceLevel',
            const DBusString('auto'),
          );
        } on Object {
          // Best effort rollback before rethrowing the original error.
        }
      }
      rethrow;
    }
  }

  @override
  Future<void> resetGpuClock() => _obj.setProperty(
    _gpuIface,
    'GpuPerformanceLevel',
    const DBusString('auto'),
  );

  @override
  Future<bool?> cpuBoost() async {
    try {
      final state = (await _obj.getProperty(
        _cpuBoostIface,
        'CpuBoostState',
      )).asUint32();
      return state != 0;
    } on DBusMethodResponseException {
      return null;
    }
  }

  @override
  Future<void> setCpuBoost({required bool enabled}) => _obj.setProperty(
    _cpuBoostIface,
    'CpuBoostState',
    DBusUint32(enabled ? 1 : 0),
  );

  @override
  Future<void> close() async {
    final client = _client;
    _client = null;
    await client?.close();
  }
}

class DBusPowerStationCpu implements CpuControlSource {
  DBusPowerStationCpu({DBusHub? hub}) : _hub = hub;

  final DBusHub? _hub;
  DBusClient? _client;
  DBusRemoteObject get _obj {
    final hub = _hub;
    final client = hub != null
        ? (hub.system ?? (throw StateError('System D-Bus unavailable')))
        : (_client ??= DBusClient.system());
    return DBusRemoteObject(
      client,
      name: _powerStation,
      path: DBusObjectPath(_powerStationCpuPath),
    );
  }

  @override
  Future<bool?> boostEnabled() async {
    try {
      return (await _obj.getProperty(_cpuIface, 'BoostEnabled')).asBoolean();
    } on DBusMethodResponseException {
      return null;
    }
  }

  @override
  Future<void> setBoostEnabled({required bool enabled}) =>
      _obj.setProperty(_cpuIface, 'BoostEnabled', DBusBoolean(enabled));

  @override
  Future<bool?> smtEnabled() async {
    try {
      return (await _obj.getProperty(_cpuIface, 'SmtEnabled')).asBoolean();
    } on DBusMethodResponseException {
      return null;
    }
  }

  @override
  Future<void> setSmtEnabled({required bool enabled}) =>
      _obj.setProperty(_cpuIface, 'SmtEnabled', DBusBoolean(enabled));

  @override
  Future<({int count, int enabled})?> cores() async {
    try {
      final o = _obj;
      final count = (await o.getProperty(_cpuIface, 'CoresCount')).asUint32();
      final enabled = (await o.getProperty(
        _cpuIface,
        'CoresEnabled',
      )).asUint32();
      if (count <= 0) return null;
      return (count: count, enabled: enabled);
    } on DBusMethodResponseException {
      return null;
    }
  }

  @override
  Future<void> setCoresEnabled(int count) =>
      _obj.setProperty(_cpuIface, 'CoresEnabled', DBusUint32(count));

  @override
  Future<void> close() async {
    final client = _client;
    _client = null;
    await client?.close();
  }
}

class DBusLogindBrightness implements LogindBrightnessSink {
  DBusLogindBrightness({DBusHub? hub}) : _hub = hub;

  final DBusHub? _hub;
  DBusClient? _client;

  @override
  Future<void> set(String subsystem, String device, int value) async {
    final hub = _hub;
    final client = hub != null
        ? (hub.system ?? (throw StateError('System D-Bus unavailable')))
        : (_client ??= DBusClient.system());
    final obj = DBusRemoteObject(
      client,
      name: 'org.freedesktop.login1',
      path: DBusObjectPath('/org/freedesktop/login1/session/auto'),
    );
    await obj.callMethod('org.freedesktop.login1.Session', 'SetBrightness', [
      DBusString(subsystem),
      DBusString(device),
      DBusUint32(value),
    ], replySignature: DBusSignature(''));
  }

  @override
  Future<void> close() async {
    final client = _client;
    _client = null;
    await client?.close();
  }
}
