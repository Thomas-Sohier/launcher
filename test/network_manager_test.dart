// The Wi-Fi and WireGuard backends on a fake NetworkManager: no D-Bus here.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/i18n/strings.dart';

import 'support/wireguard_samples.dart';

const _wlan = '$nmPath/Devices/3';
const _activating = 1;
const _activated = 2;

class _FakeSource implements NetworkManagerSource {
  _FakeSource() {
    addTearDown(_changes.close);
    addTearDown(_devices.close);
  }

  final _changes = StreamController<void>.broadcast();
  final calls = <String>[];
  final DBusObjects tree = {
    nmPath: {
      nmService: {'WirelessEnabled': true, 'WirelessHardwareEnabled': true},
    },
  };
  final profileSettings = <String, DBusInterfaces>{};
  bool down = false;

  /// State reached by the next activation; null leaves it on its way.
  int? outcome = _activated;
  bool scanRefused = false;

  void wifiDevice({int state = 100}) => tree[_wlan] = {
    nmDevice: {'DeviceType': 2, 'State': state},
    nmWireless: {'AccessPoints': <Object?>[]},
  };

  void accessPoint(
    String id,
    String ssid, {
    int strength = 80,
    int flags = 1,
    int wpa = 0,
    int rsn = 0x100,
    int mode = 2,
    int frequency = 5260,
    String? address,
    bool used = false,
  }) {
    final path = '$nmPath/AccessPoint/$id';
    if (used) tree[_wlan]![nmWireless]!['ActiveAccessPoint'] = path;
    (tree[_wlan]![nmWireless]!['AccessPoints']! as List).add(path);
    tree[path] = {
      nmAccessPoint: {
        'Ssid': utf8.encode(ssid),
        'Strength': strength,
        'Flags': flags,
        'WpaFlags': wpa,
        'RsnFlags': rsn,
        'Mode': mode,
        'Frequency': frequency,
        'HwAddress': ?address,
      },
    };
  }

  String profile(
    String id,
    String type, {
    String? ssid,
    String? mode,
    String? band,
    List<int>? bssid,
    int? active,
    bool? autoConnect,
    String? address,
  }) {
    final path = '$nmPath/Settings/$id';
    tree[path] = {nmProfile: <String, Object?>{}};
    profileSettings[path] = {
      'connection': {
        'type': type,
        'id': id,
        'uuid': 'uuid-$id',
        'autoconnect': ?autoConnect,
      },
      if (address != null)
        'ipv4': {
          'address-data': [
            {'address': address, 'prefix': 32},
          ],
        },
      if (ssid != null)
        '802-11-wireless': {
          'ssid': utf8.encode(ssid),
          if (mode != null) 'mode': mode,
          if (band != null) 'band': band,
          'bssid': ?bssid,
        },
    };
    if (active != null) _activation(path, active);
    return path;
  }

  String _activation(String profile, int state) {
    final path = profile.replaceFirst('Settings', 'ActiveConnection');
    tree[path] = {
      nmActive: {'Connection': profile, 'State': state},
    };
    return path;
  }

  void announce() => _changes.add(null);

  final _devices = StreamController<NmDeviceChange>.broadcast();

  @override
  Stream<NmDeviceChange> get deviceChanges => _devices.stream;

  void deviceGoes(int previous, int state, {String path = _wlan}) =>
      _devices.add((path: path, state: state, previous: previous));

  @override
  Future<void> setWifiPlace(String profile, NmWifiPlace place) async {
    final address = place.accessPoint?.map((b) => b.toRadixString(16));
    calls.add('place $profile ${place.band} ${address?.join(':')}');
  }

  @override
  Future<void> setAutoConnect(String profile, {required bool on}) async {
    calls.add('auto $profile $on');
    final saved = profileSettings[profile];
    final connection = saved?['connection'];
    if (saved != null && connection != null) {
      profileSettings[profile] = {
        ...saved,
        'connection': {...connection, 'autoconnect': on},
      };
    }
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<DBusObjects> objects() async =>
      down ? throw StateError('no NetworkManager') : Map.of(tree);

  @override
  Future<DBusInterfaces> settings(String path) async =>
      profileSettings[path] ?? (throw StateError('gone'));

  String _activate(String profile) {
    final path = _activation(profile, _activating);
    final reached = outcome;
    if (reached != null) {
      // As the real one: a failed activation is removed.
      scheduleMicrotask(() {
        reached == _activated
            ? _activation(profile, _activated)
            : tree.remove(path);
        announce();
      });
    }
    return path;
  }

  @override
  Future<String> activate(String profile, {String? device}) async {
    calls.add('activate $profile on $device');
    return _activate(profile);
  }

  @override
  Future<({String profile, String active})> addWifi({
    required String device,
    required String accessPoint,
    String? keyManagement,
    String? password,
  }) async {
    calls.add('add $accessPoint $keyManagement $password');
    final path = profile('new', '802-11-wireless', ssid: 'added');
    return (profile: path, active: _activate(path));
  }

  @override
  Future<void> deactivate(String active) async {
    calls.add('deactivate $active');
    tree.remove(active);
    announce();
  }

  @override
  Future<void> delete(String profile) async {
    calls.add('delete $profile');
    tree.remove(profile);
  }

  @override
  Future<void> requestScan(String device) async {
    calls.add('scan $device');
    if (scanRefused) throw StateError('Scanning not allowed');
  }

  @override
  Future<void> close() async => calls.add('close');
}

Matcher _says(String message) => throwsA(
  isA<NetworkException>().having((e) => e.message, 'message', message),
);

void main() {
  late _FakeSource source;
  setUp(() => source = _FakeSource());

  group('Wi-Fi', () {
    late LinuxWifi wifi;
    setUp(() {
      wifi = LinuxWifi(source);
      source.wifiDevice();
    });

    Future<List<WifiNetwork>> networks() async =>
        (await wifi.watch().first as WifiReady).networks;

    test(
      'one row per name, strongest signal, in use then saved first',
      () async {
        source
          ..accessPoint('1', 'Zoo', strength: 90)
          ..accessPoint('2', 'Alpha', strength: 20)
          ..accessPoint('3', 'Alpha', strength: 45)
          ..accessPoint('4', 'Saved', strength: 10)
          ..accessPoint('5', 'Used', strength: 10)
          ..accessPoint('6', '')
          ..accessPoint('7', 'Ad hoc', mode: 1)
          ..profile('s', '802-11-wireless', ssid: 'Saved')
          ..profile('u', '802-11-wireless', ssid: 'Used', active: _activated)
          ..profile('h', '802-11-wireless', ssid: 'Zoo', mode: 'ap');
        expect(await networks(), const [
          WifiNetwork(
            ssid: 'Used',
            bars: 1,
            signalPercent: 10,
            saved: true,
            link: ConnectionLink.connected,
            bands: {WifiBand.ghz5},
            seenBands: {WifiBand.ghz5},
          ),
          WifiNetwork(
            ssid: 'Saved',
            bars: 1,
            signalPercent: 10,
            saved: true,
            bands: {WifiBand.ghz5},
            seenBands: {WifiBand.ghz5},
          ),
          WifiNetwork(
            ssid: 'Alpha',
            bars: 2,
            signalPercent: 45,
            bands: {WifiBand.ghz5},
            seenBands: {WifiBand.ghz5},
          ),
          WifiNetwork(
            ssid: 'Zoo',
            signalPercent: 90,
            bands: {WifiBand.ghz5},
            seenBands: {WifiBand.ghz5},
          ),
        ]);
      },
    );

    test('what each kind of access point asks for', () async {
      source
        ..accessPoint('1', 'a-open', flags: 0, rsn: 0)
        ..accessPoint('2', 'b-owe', rsn: 0x800)
        ..accessPoint('3', 'c-wpa2')
        ..accessPoint('4', 'd-wpa3', rsn: 0x400)
        ..accessPoint('5', 'e-wep', rsn: 0)
        ..accessPoint('6', 'f-login', rsn: 0x200);
      expect((await networks()).map((n) => n.security), [
        WifiSecurity.open,
        WifiSecurity.open,
        WifiSecurity.password,
        WifiSecurity.password,
        WifiSecurity.unsupported,
        WifiSecurity.unsupported,
      ]);
    });

    test(
      'off, without an adapter, unmanaged, without NetworkManager',
      () async {
        source.tree[nmPath]![nmService]!['WirelessEnabled'] = false;
        expect(await wifi.watch().first, const WifiOff());
        source.wifiDevice(state: 10);
        expect(await wifi.watch().first, const WifiUnavailable());
        source.tree.remove(_wlan);
        expect(await wifi.watch().first, const WifiUnavailable());
        source.down = true;
        expect(await wifi.watch().first, const WifiUnavailable());
      },
    );

    test('a saved network is activated, without a password', () async {
      source
        ..accessPoint('1', 'Home')
        ..profile('h', '802-11-wireless', ssid: 'Home');
      await wifi.connect('Home');
      expect(source.calls, ['activate $nmPath/Settings/h on $_wlan']);
    });

    test('a new network is saved with what its access point uses', () async {
      source
        ..accessPoint('1', 'wpa2')
        ..accessPoint('2', 'wpa3', rsn: 0x400)
        ..accessPoint('3', 'open', flags: 0, rsn: 0);
      await wifi.connect('wpa2', password: 'secret12');
      await wifi.connect('wpa3', password: 'secret12');
      await wifi.connect('open');
      expect(source.calls, [
        'add $nmPath/AccessPoint/1 wpa-psk secret12',
        'add $nmPath/AccessPoint/2 sae secret12',
        'add $nmPath/AccessPoint/3 null null',
      ]);
    });

    test('a wrong password is not kept', () async {
      source
        ..accessPoint('1', 'Home')
        ..outcome = 4;
      await expectLater(
        wifi.connect('Home', password: 'wrong-one'),
        _says('Could not connect: check the password'),
      );
      expect(source.calls.last, 'delete $nmPath/Settings/new');
    });

    test('a saved network that fails stays saved', () async {
      source
        ..accessPoint('1', 'Home')
        ..profile('h', '802-11-wireless', ssid: 'Home')
        ..outcome = 4;
      await expectLater(
        wifi.connect('Home'),
        _says('Could not connect to this network'),
      );
      expect(source.calls, hasLength(1));
    });

    test('an activation that never ends is given up on', () async {
      Object? error;
      fakeAsync((async) {
        source
          ..accessPoint('1', 'Home')
          ..profile('h', '802-11-wireless', ssid: 'Home')
          ..outcome = null;
        wifi.connect('Home').catchError((Object e) => error = e);
        async.elapse(nmActivationTimeout - const Duration(seconds: 1));
        expect(source._changes.hasListener, isTrue);
        async.elapse(const Duration(seconds: 1));
        expect(source._changes.hasListener, isFalse);
      });
      // Cancelling a subscription completes outside the fake zone.
      await pumpEventQueue();
      expect(error, isA<NetworkException>());
    });

    test('disconnecting keeps the network, forgetting drops it', () async {
      source
        ..accessPoint('1', 'Home')
        ..profile('h', '802-11-wireless', ssid: 'Home', active: _activated);
      await wifi.disconnect('Home');
      await wifi.forget('Home');
      expect(source.calls, [
        'deactivate $nmPath/ActiveConnection/h',
        'delete $nmPath/Settings/h',
      ]);
    });

    test('the bands of a network, and the one it is kept on', () async {
      source
        ..accessPoint('1', 'Home', frequency: 2462)
        ..accessPoint('2', 'Home')
        ..accessPoint('3', 'Home', frequency: 6375)
        ..profile('h', '802-11-wireless', ssid: 'Home', band: 'a');
      final home = (await networks()).single;
      expect(home.bands, {WifiBand.ghz2, WifiBand.ghz5, WifiBand.ghz6});
      expect(home.band, WifiBand.ghz5);
    });

    test('the details of the network in use, and of another', () async {
      source
        ..accessPoint('1', 'Home', strength: 90, frequency: 6375)
        ..accessPoint(
          '2',
          'Home',
          strength: 62,
          rsn: 0x500,
          address: '02:00:00:4F:2A:B4',
        )
        ..accessPoint('3', 'Away', strength: 40, frequency: 2462)
        ..tree['$nmPath/IP4Config/7'] = {
          nmIp4Config: {
            'AddressData': [
              {'address': '192.0.2.5', 'prefix': 24},
            ],
            'Gateway': '192.0.2.1',
            'NameserverData': [
              {'address': '192.0.2.1'},
              {'address': '192.0.2.2'},
            ],
          },
        };
      source.tree[_wlan]![nmDevice]!['Ip4Config'] = '$nmPath/IP4Config/7';
      source.tree[_wlan]![nmWireless]!.addAll({
        'ActiveAccessPoint': '$nmPath/AccessPoint/2',
        'Bitrate': 866700,
        'HwAddress': '02:00:00:00:00:01',
      });
      const used = WifiDetails(
        signalPercent: 62,
        band: WifiBand.ghz5,
        frequencyMhz: 5260,
        channel: 52,
        speedMbps: 867,
        protection: WifiProtection.wpa2Wpa3,
        address: '192.0.2.5',
        gateway: '192.0.2.1',
        dns: ['192.0.2.1', '192.0.2.2'],
        accessPoint: '02:00:00:4F:2A:B4',
        hardwareAddress: '02:00:00:00:00:01',
      );
      expect(await wifi.watchDetails('Home').first, used);
      expect(
        await wifi.watchDetails('Away').first,
        const WifiDetails(
          signalPercent: 40,
          band: WifiBand.ghz2,
          frequencyMhz: 2462,
          channel: 11,
          protection: WifiProtection.wpa2,
          hardwareAddress: '02:00:00:00:00:01',
        ),
      );
      // On its way: no address yet, nor a speed.
      source.tree[_wlan]![nmDevice]!['State'] = 70;
      final joining = await wifi.watchDetails('Home').first;
      expect(joining.address, isNull);
      expect(joining.speedMbps, isNull);
      expect(joining.signalPercent, 62);
      source.down = true;
      expect(await wifi.watchDetails('Home').first, const WifiDetails());
    });

    test('the protection and the channel of each access point', () async {
      final cases = {
        'open': (0, 0, 0, 2484, WifiProtection.open, 14),
        'owe': (0, 0, 0x800, 2412, WifiProtection.enhancedOpen, 1),
        'wep': (1, 0, 0, 5180, WifiProtection.wep, 36),
        'wpa': (1, 0x100, 0, 5825, WifiProtection.wpa, 165),
        'sae': (1, 0, 0x400, 5955, WifiProtection.wpa3, 1),
        '802.1X': (1, 0, 0x200, 6375, WifiProtection.enterprise, 85),
      };
      for (final MapEntry(key: ssid, value: c) in cases.entries) {
        source.accessPoint(
          ssid,
          ssid,
          flags: c.$1,
          wpa: c.$2,
          rsn: c.$3,
          frequency: c.$4,
        );
        final details = await wifi.watchDetails(ssid).first;
        expect((details.protection, details.channel), (c.$5, c.$6));
      }
    });

    test('the bands of the adapter, though the network shows on one', () async {
      source
        ..accessPoint('1', 'Home', frequency: 6375)
        ..profile('h', '802-11-wireless', ssid: 'Home', active: _activated);
      final wireless = source.tree[_wlan]![nmWireless]!;
      // As the MT7922 of a Legion Go, then an adapter without 6 GHz.
      wireless['WirelessCapabilities'] = 0xf7f;
      expect((await networks()).single.bandChoices, WifiBand.values);
      wireless['WirelessCapabilities'] = 0x700;
      source.tree['$nmPath/AccessPoint/1']![nmAccessPoint]!['Frequency'] = 2412;
      expect((await networks()).single.bandChoices, [
        WifiBand.automatic,
        WifiBand.ghz2,
        WifiBand.ghz5,
      ]);
      wireless['WirelessCapabilities'] = 0x7f;
      expect((await networks()).single.canChooseBand, isFalse);
    });

    test('a band is written, then the network in use joined again', () async {
      source
        ..accessPoint('1', 'Home')
        ..accessPoint('2', 'Away')
        ..profile('h', '802-11-wireless', ssid: 'Home', active: _activated)
        ..profile('w', '802-11-wireless', ssid: 'Away', band: 'bg');
      await wifi.setBand('Home', WifiBand.ghz5);
      expect(source.calls, [
        'place $nmPath/Settings/h a null',
        'activate $nmPath/Settings/h on $_wlan',
      ]);
      source.calls.clear();
      await wifi.setBand('Away', WifiBand.ghz2);
      expect(source.calls, isEmpty, reason: 'already there');
      await wifi.setBand('Away', WifiBand.automatic);
      expect(source.calls, ['place $nmPath/Settings/w null null']);
    });

    test('a band that does not connect gives way to the previous', () async {
      source
        ..accessPoint('1', 'Home')
        ..profile('h', '802-11-wireless', ssid: 'Home', active: _activated)
        ..outcome = 4;
      await expectLater(
        wifi.setBand('Home', WifiBand.ghz6),
        _says('Could not connect on this band: the previous one is back'),
      );
      expect(source.calls, [
        'place $nmPath/Settings/h 6GHz null',
        'activate $nmPath/Settings/h on $_wlan',
        'place $nmPath/Settings/h null null',
        'activate $nmPath/Settings/h on $_wlan',
      ]);
    });

    test('stays on the access point in use, then lets go', () async {
      source
        ..accessPoint('1', 'Home', address: '02:00:00:4F:2A:B4', used: true)
        ..accessPoint('2', 'Home', address: '02:00:00:4F:2A:B8', strength: 90)
        ..profile(
          'h',
          '802-11-wireless',
          ssid: 'Home',
          band: 'a',
          active: _activated,
        );
      expect((await networks()).single.stays, isFalse);
      await wifi.setStays('Home', stays: false);
      expect(source.calls, isEmpty, reason: 'already so');
      await wifi.setStays('Home', stays: true);
      expect(source.calls, [
        'place $nmPath/Settings/h a 2:0:0:4f:2a:b4',
        'activate $nmPath/Settings/h on $_wlan',
      ]);
      source.calls.clear();
      source.profileSettings['$nmPath/Settings/h']!['802-11-wireless']!['bssid'] =
          [2, 0, 0, 0x4f, 0x2a, 0xb4];
      expect((await networks()).single.stays, isTrue);
      await wifi.setStays('Home', stays: false);
      expect(source.calls.first, 'place $nmPath/Settings/h a null');
    });

    test('nothing to stay on when not connected', () async {
      source
        ..accessPoint('1', 'Home', address: '02:00:00:4F:2A:B4')
        ..profile('h', '802-11-wireless', ssid: 'Home');
      await expectLater(
        wifi.setStays('Home', stays: true),
        _says('Connect to this network first'),
      );
      expect(source.calls, isEmpty);
    });

    test('staying that does not connect is undone', () async {
      source
        ..accessPoint('1', 'Home', address: '02:00:00:4F:2A:B4', used: true)
        ..profile('h', '802-11-wireless', ssid: 'Home', active: _activated)
        ..outcome = 4;
      await expectLater(
        wifi.setStays('Home', stays: true),
        _says('Could not connect: the previous setting is back'),
      );
      expect(source.calls[2], 'place $nmPath/Settings/h null null');
      expect(source.calls, hasLength(4));
    });

    test('a new band stays on the access point joined there', () async {
      source
        ..accessPoint('1', 'Home', address: '02:00:00:4F:2A:B4')
        ..accessPoint(
          '2',
          'Home',
          address: '02:00:00:4F:2A:BC',
          frequency: 6375,
          used: true,
        )
        ..profile(
          'h',
          '802-11-wireless',
          ssid: 'Home',
          bssid: [2, 0, 0, 0x4f, 0x2a, 0xb4],
          active: _activated,
        );
      await wifi.setBand('Home', WifiBand.ghz6);
      expect(source.calls, [
        'place $nmPath/Settings/h 6GHz null',
        'activate $nmPath/Settings/h on $_wlan',
        'place $nmPath/Settings/h 6GHz 2:0:0:4f:2a:bc',
        'activate $nmPath/Settings/h on $_wlan',
      ]);
    });

    test('connecting by itself is read from and written to profiles', () async {
      source
        ..accessPoint('1', 'Home')
        ..accessPoint('2', 'Away')
        ..profile('h', '802-11-wireless', ssid: 'Home')
        ..profile('h2', '802-11-wireless', ssid: 'Home', autoConnect: false)
        ..profile('a', '802-11-wireless', ssid: 'Away', autoConnect: false);
      final read = {for (final n in await networks()) n.ssid: n.autoConnect};
      expect(read, {'Home': true, 'Away': false});
      await wifi.setAutoConnect('Home', on: false);
      await wifi.setAutoConnect('Away', on: true);
      expect(source.calls, [
        'auto $nmPath/Settings/h false',
        'auto $nmPath/Settings/a true',
      ]);
      await expectLater(
        wifi.setAutoConnect('Nowhere', on: true),
        _says('This network is not saved'),
      );
    });

    test('joining again activates the profile in use, never cuts it', () async {
      source
        ..accessPoint('1', 'Home', used: true)
        ..profile('h', '802-11-wireless', ssid: 'Home', active: _activated)
        ..profile('a', '802-11-wireless', ssid: 'Away');
      await wifi.reconnect('Home');
      expect(source.calls, ['activate $nmPath/Settings/h on $_wlan']);
      await expectLater(
        wifi.reconnect('Away'),
        _says('Connect to this network first'),
      );
      source.outcome = 4;
      await expectLater(
        wifi.reconnect('Home'),
        _says('Could not connect to this network'),
      );
    });

    test('only the automatic connection of a profile changes', () {
      final profile = DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), {
        const DBusString('connection'): DBusDict.stringVariant({
          'id': const DBusString('Home'),
          'autoconnect': const DBusBoolean(false),
        }),
        const DBusString('802-11-wireless'): DBusDict.stringVariant({
          'band': const DBusString('a'),
        }),
      });
      expect(decodeDBusInterfaces(withAutoConnect(profile, on: true)), {
        'connection': {'id': 'Home', 'autoconnect': true},
        '802-11-wireless': {'band': 'a'},
      });
    });

    test('only the band and the access point of a profile change', () {
      final profile = DBusDict(DBusSignature('s'), DBusSignature('a{sv}'), {
        const DBusString('connection'): DBusDict.stringVariant({
          'id': const DBusString('Home'),
        }),
        const DBusString('802-11-wireless'): DBusDict.stringVariant({
          'ssid': DBusArray.byte(utf8.encode('Home')),
          'band': const DBusString('bg'),
          'channel': const DBusUint32(11),
          'bssid': DBusArray.byte([1, 2, 3, 4, 5, 6]),
        }),
      });
      DBusInterfaces placed(String? band, List<int>? accessPoint) =>
          decodeDBusInterfaces(
            withWifiPlace(profile, (band: band, accessPoint: accessPoint)),
          );
      final ssid = utf8.encode('Home');
      expect(placed('a', null)['802-11-wireless'], {'ssid': ssid, 'band': 'a'});
      expect(placed(null, null)['802-11-wireless'], {'ssid': ssid});
      expect(placed(null, [6, 5, 4, 3, 2, 1])['802-11-wireless'], {
        'ssid': ssid,
        'bssid': [6, 5, 4, 3, 2, 1],
      });
      expect(placed('a', null)['connection'], {'id': 'Home'});
    });

    test('a refused search is not a failure, a missing adapter is', () async {
      source.scanRefused = true;
      await wifi.scan();
      source.tree.remove(_wlan);
      await expectLater(wifi.scan(), _says('Wi-Fi is not available'));
    });

    test(
      'out of range',
      () => expectLater(
        wifi.connect('Nowhere'),
        _says('This network is out of range'),
      ),
    );
  });

  group('WireGuard', () {
    final commands = <List<String>>[];
    var exitCode = 0;
    late LinuxWireGuard tunnels;
    setUp(() {
      commands.clear();
      exitCode = 0;
      tunnels = LinuxWireGuard(
        source,
        runner: (exe, args) async {
          commands.add([exe, ...args]);
          return ProcessResult(0, exitCode, '', 'refused');
        },
      );
    });

    test('lists the tunnels only, and follows them', () async {
      source
        ..profile('work', 'wireguard')
        ..profile('Home', 'wireguard', active: _activated, address: '10.8.0.2')
        ..profile('wifi', '802-11-wireless', ssid: 'x');
      final seen = StreamIterator(tunnels.watch());
      await seen.moveNext();
      expect(
        seen.current,
        const WireGuardReady([
          WireGuardTunnel(
            id: 'uuid-Home',
            name: 'Home',
            address: '10.8.0.2',
            link: ConnectionLink.connected,
          ),
          WireGuardTunnel(id: 'uuid-work', name: 'work'),
        ]),
      );
      await tunnels.disconnect('uuid-Home');
      await seen.moveNext();
      expect(seen.current.tunnels.any((t) => t.isUp), isFalse);
      await seen.cancel();
    });

    test('without NetworkManager', () async {
      source.down = true;
      expect(await tunnels.watch().first, const WireGuardUnavailable());
      await expectLater(
        tunnels.connect('uuid-a'),
        _says('Could not connect the tunnel'),
      );
    });

    test('connects by id, and says so when the tunnel is gone', () async {
      source.profile('a', 'wireguard');
      await tunnels.connect('uuid-a');
      expect(source.calls, ['activate $nmPath/Settings/a on null']);
      await expectLater(
        tunnels.connect('uuid-b'),
        _says('This tunnel no longer exists'),
      );
    });

    test(
      'keeps autoconnect aligned with the chosen tunnel across sleep/wake',
      () async {
        source
          ..profile('home', 'wireguard', active: _activated)
          ..profile('work', 'wireguard', autoConnect: false);

        // Switching to 'work' turns autoconnect off on 'home' and on for 'work'.
        await tunnels.connect('uuid-work');
        expect(source.calls, [
          'auto $nmPath/Settings/home false',
          'auto $nmPath/Settings/work true',
          'activate $nmPath/Settings/work on null',
        ]);

        // Disconnecting 'work' turns autoconnect off so wake stays disconnected.
        source.calls.clear();
        await tunnels.disconnect('uuid-work');
        expect(source.calls, [
          'auto $nmPath/Settings/work false',
          'deactivate $nmPath/ActiveConnection/work',
        ]);
      },
    );

    test('importConfig disables default autoconnect on new tunnel', () async {
      final tunnels = LinuxWireGuard(
        source,
        runner: (exe, args) async {
          commands.add([exe, ...args]);
          source.profile('wg-home', 'wireguard');
          return ProcessResult(0, 0, '', '');
        },
      );
      await tunnels.importConfig('/home/me/wg-home.conf');
      expect(source.calls, ['auto $nmPath/Settings/wg-home false']);
    });

    test('imports through nmcli, the path as one argument', () async {
      await tunnels.importConfig('/home/me/My files/wg-home.conf');
      expect(commands.single, [
        'nmcli',
        'connection',
        'import',
        'type',
        'wireguard',
        'file',
        '/home/me/My files/wg-home.conf',
      ]);
    });

    test('a received tunnel leaves no file behind', () async {
      final runtime = await Directory.systemTemp.createTemp('runtime');
      addTearDown(() => runtime.delete(recursive: true));
      late File seen;
      late String content;
      final chmodded = <String>[];
      var exit = 0;
      final tunnels = LinuxWireGuard(
        source,
        environment: {'XDG_RUNTIME_DIR': runtime.path},
        runner: (exe, args) async {
          if (exe == 'chmod') {
            expect(args.first, '700');
            expect(Directory(args.last).listSync(), isEmpty);
            chmodded.add(args.last);
            return ProcessResult(0, 0, '', '');
          }
          seen = File(args.last);
          content = seen.readAsStringSync();
          return ProcessResult(0, exit, '', 'refused');
        },
      );
      final config = WireGuardConfig.parse(name: 'home', text: wireGuardSample);
      await tunnels.addTunnel(config);
      expect(p.basename(seen.path), 'home.conf');
      expect(p.isWithin(runtime.path, seen.path), isTrue);
      expect(content, config.text);
      expect(chmodded, [seen.parent.path], reason: 'closed while empty');
      exit = 1;
      await expectLater(
        tunnels.addTunnel(config),
        _says('Could not import this configuration'),
      );
      expect(runtime.listSync(), isEmpty);
    });

    test('refuses a bad or a taken name before running anything', () async {
      source.profile('home', 'wireguard');
      await expectLater(
        tunnels.importConfig('/x/home.conf'),
        _says('A tunnel already has this name'),
      );
      for (final name in ['my tunnel', 'a-name-far-too-long']) {
        await expectLater(
          tunnels.importConfig('/x/$name.conf'),
          _says('Rename the file: 15 characters at most, without spaces'),
        );
      }
      expect(commands, isEmpty);
      exitCode = 1;
      await expectLater(
        tunnels.importConfig('/x/broken.conf'),
        _says('Could not import this configuration'),
      );
    });

    test('fails cleanly without spawning when nmcli is missing', () async {
      final missing = LinuxWireGuard(
        source,
        probe: ProgramProbe(
          environment: const {'PATH': '/usr/bin'},
          exists: (_) async => false,
        ),
        runner: (exe, args) async {
          commands.add([exe, ...args]);
          return ProcessResult(0, 0, '', '');
        },
      );
      await expectLater(
        missing.importConfig('/x/wg-home.conf'),
        _says('Could not import this configuration'),
      );
      expect(commands, isEmpty);
    });

    test('DBusNetworkManagerSource opens no bus until first use', () async {
      var opened = 0;
      final lazy = DBusNetworkManagerSource(
        busFactory: () {
          opened++;
          throw StateError('no dbus');
        },
      );
      expect(opened, 0);
      await lazy.close();
      expect(opened, 0);
    });
  });

  group('Wi-Fi recovery', () {
    late List<List<String>> commands;
    late bool installed;
    late int exitCode;
    late LinuxWifiRecovery port;

    setUp(() {
      commands = [];
      installed = true;
      exitCode = 0;
      source.wifiDevice();
      source.tree['$nmPath/Devices/9'] = {
        nmDevice: {'DeviceType': 29},
      };
      port = LinuxWifiRecovery(
        source,
        runner: (executable, arguments) async {
          commands.add([executable, ...arguments]);
          return ProcessResult(1, exitCode, '', 'Access denied');
        },
        isInstalled: () async => installed,
      );
    });

    test('reads the link of the Wi-Fi adapter alone', () async {
      final seen = <WifiLinkChange>[];
      final subscription = port.watch().listen(seen.add);
      addTearDown(subscription.cancel);
      source
        ..deviceGoes(90, 100)
        ..deviceGoes(100, 120, path: '$nmPath/Devices/9')
        ..deviceGoes(100, 120)
        ..deviceGoes(120, 30)
        ..deviceGoes(100, 110)
        ..deviceGoes(30, 20)
        ..deviceGoes(100, 10)
        ..deviceGoes(100, 120, path: '$nmPath/Devices/gone');
      await pumpEventQueue();
      expect(seen, [
        WifiLinkChange.up,
        WifiLinkChange.lost,
        WifiLinkChange.ended,
        WifiLinkChange.ended,
        WifiLinkChange.ended,
      ]);
    });

    test('starts the root service, and nothing else', () async {
      await port.restart();
      expect(commands, [
        ['systemctl', 'start', '--no-ask-password', kWifiResetUnit],
      ]);
      exitCode = 1;
      await expectLater(port.restart(), _says('Could not restart the Wi-Fi'));
      installed = false;
      await expectLater(
        port.restart(),
        _says('The Wi-Fi recovery service is missing'),
      );
      expect(commands, hasLength(2));
    });
  });

  test('every message of the backends exists in French', () {
    const french = AppStrings('fr');
    final messages = RegExp(
      r"(?:nmGuard|NetworkException)\(\s*(?:password == null\s*\? )?'([^']+)'(?:\s*: '([^']+)')?",
    );
    final found = <String>[];
    for (final name in [
      'linux_wifi',
      'linux_wifi_recovery',
      'linux_wireguard',
      'wifi_port',
      'wifi_recovery_port',
      'wireguard_port',
      'wireguard_config',
      'phone_import_port',
      'http_phone_import',
    ]) {
      final code = File(
        'packages/launcher_network/lib/src/$name.dart',
      ).readAsStringSync();
      for (final match in messages.allMatches(code)) {
        found.addAll([?match.group(1), ?match.group(2)]);
      }
    }
    expect(found, hasLength(greaterThan(14)));
    for (final message in found) {
      expect(french.text(message), isNot(message));
    }
  });
}
