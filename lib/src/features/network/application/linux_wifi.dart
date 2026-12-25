// Wi-Fi networks through NetworkManager.

import 'dart:convert';

import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/network_manager.dart';
import 'package:switch_launcher/src/features/network/application/wifi_port.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/shared/async/state_watch.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/dbus_values.dart';

const _wirelessSetting = '802-11-wireless';

// NMDeviceType, NMDeviceState and NM80211Mode.
const _wifiDevice = 2;
const _unmanaged = 10;
const _infrastructure = 2;

// NM80211ApFlags and NM80211ApSecurityFlags.
const _privacy = 0x1;
const _psk = 0x100;
const _sae = 0x400;
const _owe = 0x800;

class _AccessPoint {
  _AccessPoint(this.path, Map<String, Object?> properties)
    : ssid = _ssid(properties['Ssid']),
      strength = properties['Strength'] as int? ?? 0,
      _mode = properties['Mode'],
      _private = (properties['Flags'] as int? ?? 0) & _privacy != 0,
      _keys =
          (properties['WpaFlags'] as int? ?? 0) |
          (properties['RsnFlags'] as int? ?? 0);

  final String path;
  final String ssid;

  /// 0 to 100.
  final int strength;
  final Object? _mode;
  final bool _private;
  final int _keys;

  /// Hidden networks have no name.
  bool get isListed => _mode == _infrastructure && ssid.isNotEmpty;

  /// `key-mgmt` of a new profile; null for an open network.
  String? get keyManagement => switch (_keys) {
    final keys when keys & _psk != 0 => 'wpa-psk',
    final keys when keys & _sae != 0 => 'sae',
    final keys when keys & _owe != 0 => 'owe',
    _ => null,
  };

  WifiSecurity get security => switch (keyManagement) {
    'wpa-psk' || 'sae' => WifiSecurity.password,
    'owe' => WifiSecurity.open,
    _ => _private ? WifiSecurity.unsupported : WifiSecurity.open,
  };
}

/// A name is bytes, nearly always UTF-8.
String _ssid(Object? bytes) =>
    bytes is List ? utf8.decode(bytes.cast<int>(), allowMalformed: true) : '';

class LinuxWifi implements WifiPort {
  LinuxWifi(this._source);

  final NetworkManagerSource _source;

  @override
  Stream<WifiState> watch() => watchState(
    read: _read,
    changes: _source.changes,
    pollEvery: (_) => null,
    fallback: nmFallbackPollInterval,
    name: 'LinuxWifi',
    logger: Log.network,
  );

  Future<WifiState> _read() async {
    try {
      final objects = await _source.objects();
      final device = _device(objects);
      if (device == null) return const WifiUnavailable();
      final manager = objects[nmPath]?[nmService];
      if (manager?['WirelessEnabled'] != true ||
          manager?['WirelessHardwareEnabled'] == false) {
        return const WifiOff();
      }
      return WifiReady(
        _networks(_accessPoints(objects, device), await _saved(objects)),
      );
    } on Object catch (e) {
      Log.network.warning('NetworkManager unreadable', e);
      return const WifiUnavailable();
    }
  }

  static List<WifiNetwork> _networks(
    List<_AccessPoint> accessPoints,
    Map<String, List<NmProfile>> saved,
  ) {
    final networks = <String, WifiNetwork>{};
    // The strongest access point speaks for the network.
    for (final point in accessPoints) {
      networks.putIfAbsent(point.ssid, () {
        final profiles = saved[point.ssid];
        return WifiNetwork(
          ssid: point.ssid,
          bars: wifiBars(point.strength / 100),
          security: point.security,
          saved: profiles != null,
          link: profiles?.first.link ?? ConnectionLink.disconnected,
        );
      });
    }
    // Not by signal: the rows would move under the cursor.
    int rank(WifiNetwork network) => network.link != ConnectionLink.disconnected
        ? 0
        : network.saved
        ? 1
        : 2;
    return List.unmodifiable(
      networks.values.toList()..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        if (byRank != 0) return byRank;
        final byName = a.ssid.toLowerCase().compareTo(b.ssid.toLowerCase());
        return byName != 0 ? byName : a.ssid.compareTo(b.ssid);
      }),
    );
  }

  /// Path of the first managed Wi-Fi adapter.
  static String? _device(DBusObjects objects) => objects.entries
      .where((entry) {
        final device = entry.value[nmDevice];
        return device?['DeviceType'] == _wifiDevice &&
            (device?['State'] as int? ?? 0) > _unmanaged;
      })
      .map((entry) => entry.key)
      .firstOrNull;

  /// The networks [device] sees, strongest first.
  static List<_AccessPoint> _accessPoints(DBusObjects objects, String device) {
    final paths = objects[device]?[nmWireless]?['AccessPoints'] as List? ?? [];
    return [
        for (final path in paths.cast<String>())
          if (objects[path]?[nmAccessPoint] case final properties?)
            _AccessPoint(path, properties),
      ].where((point) => point.isListed).toList()
      ..sort((a, b) => b.strength.compareTo(a.strength));
  }

  /// Saved connections by network name, the one in use first.
  Future<Map<String, List<NmProfile>>> _saved(DBusObjects objects) async {
    final saved = <String, List<NmProfile>>{};
    for (final profile in await _source.profiles(objects)) {
      final wireless = profile.settings[_wirelessSetting];
      // This machine's own hotspot is not a network to join.
      if (wireless == null || wireless['mode'] == 'ap') continue;
      final sameName = saved.putIfAbsent(_ssid(wireless['ssid']), () => []);
      profile.active == null
          ? sameName.add(profile)
          : sameName.insert(0, profile);
    }
    return saved;
  }

  static const _notAvailable = NetworkException('Wi-Fi is not available');

  @override
  Future<void> scan() => nmGuard('Could not search for networks', () async {
    final device = _device(await _source.objects());
    if (device == null) throw _notAvailable;
    try {
      await _source.requestScan(device);
    } on Object catch (e) {
      // Refused while a search runs or has just ended: its results are fresh.
      Log.network.info('Wi-Fi search refused: $e');
    }
  });

  @override
  Future<void> connect(String ssid, {String? password}) =>
      nmGuard('Could not connect to this network', () async {
        final objects = await _source.objects();
        final device = _device(objects);
        if (device == null) throw _notAvailable;
        final profile = (await _saved(objects))[ssid]?.first;
        if (profile != null) {
          final active = await _source.activate(profile.path, device: device);
          if (await _source.succeeds(active)) return;
          throw const NetworkException('Could not connect to this network');
        }
        final point = _accessPoints(
          objects,
          device,
        ).where((point) => point.ssid == ssid).firstOrNull;
        if (point == null) {
          throw const NetworkException('This network is out of range');
        }
        final added = await _source.addWifi(
          device: device,
          accessPoint: point.path,
          keyManagement: point.keyManagement,
          password: password,
        );
        if (await _source.succeeds(added.active)) return;
        // Kept, it would be tried again with the same wrong password.
        await _source.delete(added.profile);
        throw NetworkException(
          password == null
              ? 'Could not connect to this network'
              : 'Could not connect: check the password',
        );
      });

  @override
  Future<void> disconnect(String ssid) =>
      nmGuard('Could not disconnect from this network', () async {
        for (final profile in await _profilesOf(ssid)) {
          if (profile.active case final active?) {
            await _source.deactivate(active);
          }
        }
      });

  @override
  Future<void> forget(String ssid) =>
      nmGuard('Could not forget this network', () async {
        for (final profile in await _profilesOf(ssid)) {
          await _source.delete(profile.path);
        }
      });

  Future<List<NmProfile>> _profilesOf(String ssid) async =>
      (await _saved(await _source.objects()))[ssid] ?? const [];

  @override
  Future<void> dispose() => _source.close();
}
