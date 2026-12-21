// Sources D-Bus réelles du menu rapide. Jamais construites par les tests
// (socket AF_UNIX réel = écran bleu Windows) : le port reçoit des factices.

import 'package:dbus/dbus.dart';
import 'package:switch_launcher/src/features/quick_menu/application/backlight.dart';
import 'package:switch_launcher/src/features/quick_menu/application/steamos_manager_source.dart';

const _manager = 'com.steampowered.SteamOSManager1';
const _managerPath = '/com/steampowered/SteamOSManager1';
const _profileIface = 'com.steampowered.SteamOSManager1.PerformanceProfile1';
const _gpuIface = 'com.steampowered.SteamOSManager1.GpuPerformanceLevel1';
const _tdpIface = 'com.steampowered.SteamOSManager1.TdpLimit1';

class DBusSteamOsManager implements SteamOsManagerSource {
  DBusClient? _client;
  DBusRemoteObject get _obj => DBusRemoteObject(
    _client ??= DBusClient.session(),
    name: _manager,
    path: DBusObjectPath(_managerPath),
  );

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
    await o.setProperty(
      _gpuIface,
      'GpuPerformanceLevel',
      const DBusString('manual'),
    );
    await o.setProperty(_gpuIface, 'ManualGpuClock', DBusUint32(mhz));
  }

  @override
  Future<void> resetGpuClock() => _obj.setProperty(
    _gpuIface,
    'GpuPerformanceLevel',
    const DBusString('auto'),
  );

  @override
  Future<void> close() async {
    final client = _client;
    _client = null;
    await client?.close();
  }
}

class DBusLogindBrightness implements LogindBrightnessSink {
  DBusClient? _client;

  @override
  Future<void> set(String subsystem, String device, int value) async {
    final obj = DBusRemoteObject(
      _client ??= DBusClient.system(),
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
