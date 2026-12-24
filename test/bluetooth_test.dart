import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_port.dart';
import 'package:switch_launcher/src/features/bluetooth/application/linux_bluetooth.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_container.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this.callback);

  final Duration duration;
  final void Function() callback;
  bool cancelled = false;
  int _tick = 0;

  @override
  void cancel() {
    cancelled = true;
  }

  @override
  bool get isActive => !cancelled;

  @override
  int get tick => _tick;

  void fire() {
    if (cancelled) return;
    _tick++;
    callback();
  }
}

class _FakeBluezSource implements BluezSource {
  Map<String, Map<String, Map<String, Object?>>> objects = {};
  final StreamController<BluezEvent> _events =
      StreamController<BluezEvent>.broadcast();

  final List<String> calls = [];
  Exception? nextError;
  bool failManagedObjects = false;
  Completer<void>? pairCompleter;

  @override
  Stream<BluezEvent> get events => _events.stream;

  void emit(BluezEvent event) => _events.add(event);

  @override
  Future<Map<String, Map<String, Map<String, Object?>>>>
  getManagedObjects() async {
    calls.add('getManagedObjects');
    if (failManagedObjects) throw StateError('org.bluez unavailable');
    return objects;
  }

  @override
  Future<void> setAdapterPowered(
    String adapterPath, {
    required bool powered,
  }) async {
    calls.add('setPowered:$adapterPath:$powered');
    if (nextError case final err?) throw err;
  }

  @override
  Future<void> startDiscovery(String adapterPath) async {
    calls.add('startDiscovery:$adapterPath');
    if (nextError case final err?) throw err;
  }

  @override
  Future<void> stopDiscovery(String adapterPath) async {
    calls.add('stopDiscovery:$adapterPath');
    if (nextError case final err?) throw err;
  }

  @override
  Future<void> pair(String devicePath) async {
    calls.add('pair:$devicePath');
    if (nextError case final err?) throw err;
    if (pairCompleter != null) await pairCompleter!.future;
  }

  @override
  Future<void> setTrusted(String devicePath, {required bool trusted}) async {
    calls.add('setTrusted:$devicePath:$trusted');
    if (nextError case final err?) throw err;
  }

  @override
  Future<void> connect(String devicePath) async {
    calls.add('connect:$devicePath');
    if (nextError case final err?) throw err;
  }

  @override
  Future<void> disconnect(String devicePath) async {
    calls.add('disconnect:$devicePath');
    if (nextError case final err?) throw err;
  }

  @override
  Future<void> removeDevice(String adapterPath, String devicePath) async {
    calls.add('remove:$adapterPath:$devicePath');
    if (nextError case final err?) throw err;
  }

  @override
  Future<void> close() async {
    calls.add('close');
    await _events.close();
  }
}

Map<String, Map<String, Object?>> _adapter({
  bool powered = true,
  bool discovering = false,
}) => {
  'org.bluez.Adapter1': {'Powered': powered, 'Discovering': discovering},
};

Map<String, Map<String, Object?>> _device({
  required String address,
  String name = '',
  String alias = '',
  String icon = '',
  int? classValue,
  bool paired = false,
  bool connected = false,
  bool trusted = false,
  int? rssi,
  int? battery,
}) => {
  'org.bluez.Device1': {
    'Address': address,
    if (name.isNotEmpty) 'Name': name,
    if (alias.isNotEmpty) 'Alias': alias,
    if (icon.isNotEmpty) 'Icon': icon,
    if (classValue != null) 'Class': classValue,
    'Paired': paired,
    'Connected': connected,
    'Trusted': trusted,
    if (rssi != null) 'RSSI': rssi,
  },
  if (battery != null) 'org.bluez.Battery1': {'Percentage': battery},
};

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'emits BluetoothUnavailable when BlueZ has no adapter or fails',
    () async {
      final source = _FakeBluezSource()..failManagedObjects = true;
      final bt = LinuxBluetooth(source: source);
      addTearDown(bt.dispose);

      final states = <BluetoothState>[];
      final sub = bt.watch().listen(states.add);
      addTearDown(sub.cancel);
      await _pump();

      expect(states.last, const BluetoothUnavailable());
      await expectLater(
        bt.startDiscovery(),
        throwsA(isA<BluetoothException>()),
      );
    },
  );

  test('emits BluetoothPoweredOff and powers adapter on', () async {
    final source = _FakeBluezSource()
      ..objects = {'/org/bluez/hci0': _adapter(powered: false)};
    final bt = LinuxBluetooth(source: source);
    addTearDown(bt.dispose);

    final states = <BluetoothState>[];
    final sub = bt.watch().listen(states.add);
    addTearDown(sub.cancel);
    await _pump();

    expect(states.last, const BluetoothPoweredOff());
    await expectLater(bt.startDiscovery(), throwsA(isA<BluetoothException>()));

    await bt.setPowered(powered: true);
    await _pump();
    expect(source.calls, contains('setPowered:/org/bluez/hci0:true'));
    expect(states.last, isA<BluetoothReady>());
  });

  test(
    'filters unnamed BLE noise and sorts connected/paired/gamepads/name',
    () async {
      final source = _FakeBluezSource()
        ..objects = {
          '/org/bluez/hci0': _adapter(),
          '/org/bluez/hci0/dev_11': _device(
            address: '11:11:11:11:11:11',
            rssi: -40,
          ),
          '/org/bluez/hci0/dev_22': _device(
            address: '22:22:22:22:22:22',
            name: '22:22:22:22:22:22',
            rssi: -30,
          ),
          '/org/bluez/hci0/dev_33': _device(
            address: '33:33:33:33:33:33',
            name: 'Headset',
            rssi: -50,
          ),
          '/org/bluez/hci0/dev_44': _device(
            address: '44:44:44:44:44:44',
            name: '8BitDo Pro 2',
            icon: 'input-gaming',
            rssi: -70,
          ),
          '/org/bluez/hci0/dev_55': _device(
            address: '55:55:55:55:55:55',
            name: 'DualSense',
            icon: 'input-gaming',
            rssi: -60,
          ),
          '/org/bluez/hci0/dev_66': _device(
            address: '66:66:66:66:66:66',
            name: 'Switch Pro',
            icon: 'input-gaming',
            paired: true,
          ),
          '/org/bluez/hci0/dev_77': _device(
            address: '77:77:77:77:77:77',
            alias: 'Xbox Pad',
            icon: 'input-gaming',
            paired: true,
            connected: true,
            battery: 85,
          ),
        };
      final bt = LinuxBluetooth(source: source);
      addTearDown(bt.dispose);

      final states = <BluetoothState>[];
      final sub = bt.watch().listen(states.add);
      addTearDown(sub.cancel);
      await _pump();

      final ready = states.last as BluetoothReady;
      expect(ready.devices.map((d) => d.address).toList(), [
        '77:77:77:77:77:77', // connected
        '66:66:66:66:66:66', // paired
        '44:44:44:44:44:44', // gamepad "8BitDo", despite its weaker signal
        '55:55:55:55:55:55', // gamepad "DualSense"
        '33:33:33:33:33:33', // named non-gamepad
      ]);
      expect(ready.devices.first.batteryPercent, 85);
      expect(ready.devices.first.name, 'Xbox Pad');
    },
  );

  test('starts discovery, auto-stops on timeout, and stops manually', () async {
    final timers = <_FakeTimer>[];
    final source = _FakeBluezSource()
      ..objects = {'/org/bluez/hci0': _adapter()};
    final bt = LinuxBluetooth(
      source: source,
      createTimer: (d, cb) {
        final t = _FakeTimer(d, cb);
        timers.add(t);
        return t;
      },
    );
    addTearDown(bt.dispose);

    final states = <BluetoothState>[];
    final sub = bt.watch().listen(states.add);
    addTearDown(sub.cancel);
    await _pump();

    await bt.startDiscovery();
    await _pump();
    expect((states.last as BluetoothReady).scanning, isTrue);
    expect(timers, hasLength(1));
    expect(timers.single.duration, const Duration(seconds: 30));

    timers.single.fire();
    await _pump();
    expect(source.calls, contains('stopDiscovery:/org/bluez/hci0'));
    expect((states.last as BluetoothReady).scanning, isFalse);

    await bt.startDiscovery();
    await bt.stopDiscovery();
    await _pump();
    expect((states.last as BluetoothReady).scanning, isFalse);
    expect(timers.last.cancelled, isTrue);
  });

  test(
    'pairAndConnect pairs, trusts, connects, and tracks busyAddress',
    () async {
      final pairGate = Completer<void>();
      final source = _FakeBluezSource()
        ..pairCompleter = pairGate
        ..objects = {
          '/org/bluez/hci0': _adapter(),
          '/org/bluez/hci0/dev_AA': _device(
            address: 'AA:BB:CC:DD:EE:FF',
            name: '8BitDo Ultimate',
            icon: 'input-gaming',
          ),
        };
      final bt = LinuxBluetooth(source: source);
      addTearDown(bt.dispose);

      final states = <BluetoothState>[];
      final sub = bt.watch().listen(states.add);
      addTearDown(sub.cancel);
      await _pump();

      final future = bt.pairAndConnect('AA:BB:CC:DD:EE:FF');
      await _pump();
      expect((states.last as BluetoothReady).busyAddress, 'AA:BB:CC:DD:EE:FF');

      pairGate.complete();
      await future;
      await _pump();

      final ready = states.last as BluetoothReady;
      expect(ready.busyAddress, isNull);
      expect(ready.devices.single.paired, isTrue);
      expect(ready.devices.single.trusted, isTrue);
      expect(ready.devices.single.connected, isTrue);
      expect(source.calls, [
        'getManagedObjects',
        'pair:/org/bluez/hci0/dev_AA',
        'setTrusted:/org/bluez/hci0/dev_AA:true',
        'connect:/org/bluez/hci0/dev_AA',
      ]);
    },
  );

  test('connect, disconnect, remove, and error translation', () async {
    final source = _FakeBluezSource()
      ..objects = {
        '/org/bluez/hci0': _adapter(),
        '/org/bluez/hci0/dev_AA': _device(
          address: 'AA:BB:CC:DD:EE:FF',
          name: 'DualSense Wireless Controller',
          icon: 'input-gaming',
          paired: true,
        ),
      };
    final bt = LinuxBluetooth(source: source);
    addTearDown(bt.dispose);

    final states = <BluetoothState>[];
    final sub = bt.watch().listen(states.add);
    addTearDown(sub.cancel);
    await _pump();

    await bt.connect('AA:BB:CC:DD:EE:FF');
    await _pump();
    expect((states.last as BluetoothReady).devices.single.connected, isTrue);

    await bt.disconnect('AA:BB:CC:DD:EE:FF');
    await _pump();
    expect((states.last as BluetoothReady).devices.single.connected, isFalse);

    source.nextError = Exception('org.bluez.Error.Failed');
    await expectLater(
      bt.connect('AA:BB:CC:DD:EE:FF'),
      throwsA(
        isA<BluetoothException>().having(
          (e) => e.messageKey,
          'messageKey',
          'Could not connect Bluetooth controller',
        ),
      ),
    );
    await _pump();
    expect((states.last as BluetoothReady).busyAddress, isNull);

    source.nextError = null;
    await bt.remove('AA:BB:CC:DD:EE:FF');
    await _pump();
    expect((states.last as BluetoothReady).devices, isEmpty);
  });

  test(
    'reacts to InterfacesAdded, PropertiesChanged, and InterfacesRemoved',
    () async {
      final source = _FakeBluezSource()
        ..objects = {'/org/bluez/hci0': _adapter()};
      final bt = LinuxBluetooth(source: source);
      addTearDown(bt.dispose);

      final states = <BluetoothState>[];
      final sub = bt.watch().listen(states.add);
      addTearDown(sub.cancel);
      await _pump();

      source.emit(
        BluezInterfacesAdded(
          '/org/bluez/hci0/dev_01',
          _device(
            address: '01:02:03:04:05:06',
            name: 'Xbox Wireless Controller',
            icon: 'input-gaming',
          ),
        ),
      );
      await _pump();
      expect((states.last as BluetoothReady).devices, hasLength(1));

      source.emit(
        const BluezPropertiesChanged(
          '/org/bluez/hci0/dev_01',
          'org.bluez.Device1',
          {'Connected': true},
          [],
        ),
      );
      source.emit(
        const BluezInterfacesAdded('/org/bluez/hci0/dev_01', {
          'org.bluez.Battery1': {'Percentage': 64},
        }),
      );
      await _pump();
      final updated = (states.last as BluetoothReady).devices.single;
      expect(updated.connected, isTrue);
      expect(updated.batteryPercent, 64);

      source.emit(
        const BluezInterfacesRemoved('/org/bluez/hci0/dev_01', [
          'org.bluez.Device1',
        ]),
      );
      await _pump();
      expect((states.last as BluetoothReady).devices, isEmpty);
    },
  );

  test(
    'publishes nothing when an announcement changes nothing shown',
    () async {
      final source = _FakeBluezSource()
        ..objects = {
          '/org/bluez/hci0': _adapter(),
          '/org/bluez/hci0/dev_01': _device(
            address: '01:02:03:04:05:06',
            name: 'DualSense',
          ),
        };
      final bt = LinuxBluetooth(source: source);
      addTearDown(bt.dispose);

      final states = <BluetoothState>[];
      final sub = bt.watch().listen(states.add);
      addTearDown(sub.cancel);
      await _pump();
      states.clear();

      source
        ..emit(
          const BluezPropertiesChanged(
            '/org/bluez/hci0/dev_01',
            'org.bluez.Device1',
            {
              'RSSI': -48,
              'TxPower': 4,
              'ManufacturerData': <Object, Object>{},
              'ServiceData': <Object, Object>{},
            },
            [],
          ),
        )
        // Unnamed noise, never listed.
        ..emit(
          BluezInterfacesAdded(
            '/org/bluez/hci0/dev_02',
            _device(address: '0A:0B:0C:0D:0E:0F'),
          ),
        );
      await _pump();
      expect(states, isEmpty);
    },
  );

  testWidgets(
    'a signal announcement rebuilds nothing on the Controllers page',
    (tester) async {
      final source = _FakeBluezSource()
        ..objects = {
          '/org/bluez/hci0': _adapter(),
          '/org/bluez/hci0/dev_01': _device(
            address: '01:02:03:04:05:06',
            name: 'DualSense',
            rssi: -70,
          ),
        };
      final input = ManualInputService();
      await input.start([]);
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          bluetoothPortProvider.overrideWithValue(
            LinuxBluetooth(source: source),
          ),
          assetsRootProvider.overrideWithValue(''),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await input.dispose();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: LauncherScope(
              theme: LauncherTheme(accent: Colors.cyan),
              strings: const AppStrings('en'),
              assetsRoot: '',
              child: const ControllersContainer(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      var rebuilds = 0;
      debugOnRebuildDirtyWidget = (_, _) => rebuilds++;
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      Future<void> announce(
        String interface,
        Map<String, Object?> changed,
      ) async {
        rebuilds = 0;
        source.emit(
          BluezPropertiesChanged(
            '/org/bluez/hci0/dev_01',
            interface,
            changed,
            const [],
          ),
        );
        await tester.pumpAndSettle();
      }

      await announce('org.bluez.Device1', {'RSSI': -40});
      expect(rebuilds, 0);

      await announce('org.bluez.Device1', {'Alias': 'DualSense Edge'});
      expect(rebuilds, isPositive);
      expect(find.text('DualSense Edge'), findsOneWidget);

      await announce('org.bluez.Device1', {'Connected': true});
      expect(rebuilds, isPositive);

      await announce('org.bluez.Battery1', {'Percentage': 64});
      expect(find.text('64 %'), findsOneWidget);

      source.emit(
        BluezInterfacesAdded(
          '/org/bluez/hci0/dev_02',
          _device(address: '0A:0B:0C:0D:0E:0F', name: '8BitDo Pro 2'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('8BitDo Pro 2'), findsOneWidget);

      // The reset has to happen before the binding checks its debug hooks.
      debugOnRebuildDirtyWidget = null;
    },
  );
}
