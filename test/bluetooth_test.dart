import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_container.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _FakeBluezSource implements BluezSource {
  Map<String, Map<String, Map<String, Object?>>> objects = {};
  final StreamController<BluezEvent> _events =
      StreamController<BluezEvent>.broadcast();

  @override
  Stream<BluezEvent> get events => _events.stream;

  void emit(BluezEvent event) => _events.add(event);

  @override
  Future<Map<String, Map<String, Map<String, Object?>>>>
  getManagedObjects() async => objects;

  @override
  Future<void> setAdapterPowered(
    String adapterPath, {
    required bool powered,
  }) async {}

  @override
  Future<void> startDiscovery(String adapterPath) async {}

  @override
  Future<void> stopDiscovery(String adapterPath) async {}

  @override
  Future<void> pair(String devicePath) async {}

  @override
  Future<void> setTrusted(String devicePath, {required bool trusted}) async {}

  @override
  Future<void> connect(String devicePath) async {}

  @override
  Future<void> disconnect(String devicePath) async {}

  @override
  Future<void> removeDevice(String adapterPath, String devicePath) async {}

  @override
  Future<void> close() async => _events.close();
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
  int? rssi,
}) => {
  'org.bluez.Device1': {
    'Address': address,
    if (name.isNotEmpty) 'Name': name,
    'Paired': false,
    'Connected': false,
    'Trusted': false,
    if (rssi != null) 'RSSI': rssi,
  },
};

void main() {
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
