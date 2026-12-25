// Wi-Fi networks through NetworkManager.

import 'dart:convert';

import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/network_manager.dart';
import 'package:switch_launcher/src/features/network/application/wifi_port.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/shared/async/state_watch.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/dbus_values.dart';

// NM80211Mode.
const _infrastructure = 2;

// NM80211ApFlags and NM80211ApSecurityFlags.
const _privacy = 0x1;
const _psk = 0x100;
const _enterprise = 0x200;
const _sae = 0x400;
const _owe = 0x800;

// NMDeviceWifiCapabilities.
const _bandsKnown = 0x100;
const _bandFlags = {
  WifiBand.ghz2: 0x200,
  WifiBand.ghz5: 0x400,
  WifiBand.ghz6: 0x800,
};

/// `band` of a profile; none when automatic.
const _bandNames = {
  WifiBand.ghz2: 'bg',
  WifiBand.ghz5: 'a',
  WifiBand.ghz6: '6GHz',
};

/// The band of a [frequency] in MHz.
WifiBand? _bandOf(Object? frequency) => switch (frequency) {
  final int mhz when mhz >= 5925 => WifiBand.ghz6,
  final int mhz when mhz >= 4900 => WifiBand.ghz5,
  final int mhz when mhz >= 2400 => WifiBand.ghz2,
  _ => null,
};

/// The channel of a [frequency] in MHz.
int? _channelOf(int frequency) => switch (_bandOf(frequency)) {
  WifiBand.ghz2 when frequency == 2484 => 14,
  WifiBand.ghz2 => (frequency - 2407) ~/ 5,
  WifiBand.ghz5 => (frequency - 5000) ~/ 5,
  WifiBand.ghz6 => (frequency - 5950) ~/ 5,
  WifiBand.automatic || null => null,
};

class _AccessPoint {
  _AccessPoint(this.path, Map<String, Object?> properties)
    : ssid = _ssid(properties['Ssid']),
      strength = properties['Strength'] as int? ?? 0,
      frequency = properties['Frequency'] as int? ?? 0,
      _hasRsn = (properties['RsnFlags'] as int? ?? 0) != 0,
      _mode = properties['Mode'],
      _private = (properties['Flags'] as int? ?? 0) & _privacy != 0,
      _keys =
          (properties['WpaFlags'] as int? ?? 0) |
          (properties['RsnFlags'] as int? ?? 0);

  final String path;
  final String ssid;

  /// 0 to 100.
  final int strength;

  /// In MHz; 0 when not known.
  final int frequency;
  final bool _hasRsn;
  final Object? _mode;
  final bool _private;
  final int _keys;

  WifiBand? get band => _bandOf(frequency);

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

  WifiProtection get protection => switch (_keys) {
    final keys when keys & _enterprise != 0 => WifiProtection.enterprise,
    final keys when keys & _psk != 0 =>
      keys & _sae != 0
          ? WifiProtection.wpa2Wpa3
          : _hasRsn
          ? WifiProtection.wpa2
          : WifiProtection.wpa,
    final keys when keys & _sae != 0 => WifiProtection.wpa3,
    final keys when keys & _owe != 0 => WifiProtection.enhancedOpen,
    _ => _private ? WifiProtection.wep : WifiProtection.open,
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
        _networks(
          _accessPoints(objects, device),
          await _saved(objects),
          _adapterBands(objects[device]?[nmWireless]?['WirelessCapabilities']),
        ),
      );
    } on Object catch (e) {
      Log.network.warning('NetworkManager unreadable', e);
      return const WifiUnavailable();
    }
  }

  @override
  Stream<WifiDetails> watchDetails(String ssid) => watchState(
    read: () => _readDetails(ssid),
    changes: _source.changes,
    pollEvery: (_) => null,
    fallback: nmFallbackPollInterval,
    // Not the name of the network: this goes to the log.
    name: 'LinuxWifi details',
    logger: Log.network,
  );

  Future<WifiDetails> _readDetails(String ssid) async {
    try {
      final objects = await _source.objects();
      final path = _device(objects);
      if (path == null) return const WifiDetails();
      final device = objects[path]?[nmDevice];
      final wireless = objects[path]?[nmWireless];
      final points = _accessPoints(
        objects,
        path,
      ).where((point) => point.ssid == ssid);
      final used = points
          .where((point) => point.path == wireless?['ActiveAccessPoint'])
          .firstOrNull;
      final point = used ?? points.firstOrNull;
      final connected = used != null && device?['State'] == nmActivated;
      final config = connected ? objects[device?['Ip4Config']] : null;
      final ip = config?[nmIp4Config];
      final speed = connected ? wireless!['Bitrate'] as int? ?? 0 : 0;
      final frequency = point?.frequency ?? 0;
      return WifiDetails(
        signalPercent: point?.strength,
        band: point?.band,
        frequencyMhz: frequency == 0 ? null : frequency,
        channel: _channelOf(frequency),
        // In kbit/s.
        speedMbps: speed == 0 ? null : (speed / 1000).round(),
        protection: point?.protection,
        address: _addresses(ip?['AddressData']).firstOrNull,
        gateway: _filled(ip?['Gateway']),
        dns: _addresses(ip?['NameserverData']),
        hardwareAddress: _filled(wireless?['HwAddress']),
      );
    } on Object catch (e) {
      Log.network.warning('NetworkManager unreadable', e);
      return const WifiDetails();
    }
  }

  static String? _filled(Object? text) =>
      text is String && text.isNotEmpty ? text : null;

  /// The `address` of each entry of an `aa{sv}`.
  static List<String> _addresses(Object? entries) => List.unmodifiable([
    if (entries is List)
      for (final entry in entries)
        if (entry case {'address': final String address}) address,
  ]);

  static List<WifiNetwork> _networks(
    List<_AccessPoint> accessPoints,
    Map<String, List<NmProfile>> saved,
    Set<WifiBand> adapterBands,
  ) {
    final networks = <String, WifiNetwork>{};
    final bands = <String, Set<WifiBand>>{};
    for (final point in accessPoints) {
      if (point.band case final band?) (bands[point.ssid] ??= {}).add(band);
    }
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
          band: _savedBand(profiles?.first),
          bands: Set.unmodifiable({...adapterBands, ...?bands[point.ssid]}),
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

  /// None when the driver does not tell.
  static Set<WifiBand> _adapterBands(Object? capabilities) => {
    if (capabilities is int && capabilities & _bandsKnown != 0)
      for (final MapEntry(key: band, value: flag) in _bandFlags.entries)
        if (capabilities & flag != 0) band,
  };

  static WifiBand _savedBand(NmProfile? profile) {
    final name = profile?.settings[nmWirelessSetting]?['band'];
    return _bandNames.entries
            .where((entry) => entry.value == name)
            .firstOrNull
            ?.key ??
        WifiBand.automatic;
  }

  /// Path of the first managed Wi-Fi adapter.
  static String? _device(DBusObjects objects) => objects.entries
      .where((entry) {
        final device = entry.value[nmDevice];
        return device?['DeviceType'] == nmWifiDevice &&
            (device?['State'] as int? ?? 0) > nmUnmanaged;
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
      final wireless = profile.settings[nmWirelessSetting];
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

  @override
  Future<void> setBand(String ssid, WifiBand band) =>
      nmGuard('Could not change the band', () async {
        final objects = await _source.objects();
        final profile = (await _saved(objects))[ssid]?.first;
        if (profile == null) {
          throw const NetworkException('This network is not saved');
        }
        final before = _savedBand(profile);
        if (band == before) return;
        await _source.setWifiBand(profile.path, _bandNames[band]);
        // The band only counts from the next connection on.
        if (profile.link == ConnectionLink.disconnected) return;
        final device = _device(objects);
        if (await _rejoined(profile.path, device)) return;
        await _source.setWifiBand(profile.path, _bandNames[before]);
        await _rejoined(profile.path, device);
        throw const NetworkException(
          'Could not connect on this band: the previous one is back',
        );
      });

  Future<bool> _rejoined(String profile, String? device) async {
    try {
      return await _source.succeeds(
        await _source.activate(profile, device: device),
      );
    } on Object catch (e) {
      Log.network.warning('Wi-Fi not joined again', e);
      return false;
    }
  }

  Future<List<NmProfile>> _profilesOf(String ssid) async =>
      (await _saved(await _source.objects()))[ssid] ?? const [];

  @override
  Future<void> dispose() => _source.close();
}
