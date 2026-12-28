import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_port.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/legion_go_battery_parser.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/models/controllers_touch.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _FakeBluetoothPort implements BluetoothPort {
  final _controller = StreamController<BluetoothState>.broadcast();
  BluetoothState current = const BluetoothUnavailable();
  final List<String> calls = [];

  void emit(BluetoothState next) {
    current = next;
    _controller.add(next);
  }

  @override
  Stream<BluetoothState> watch() => Stream.multi((c) {
    c.add(current);
    final sub = _controller.stream.listen(c.add, onDone: c.close);
    c.onCancel = sub.cancel;
  });

  @override
  Future<void> setPowered({required bool powered}) async {
    calls.add('setPowered:$powered');
  }

  @override
  Future<void> startDiscovery() async => calls.add('startDiscovery');

  @override
  Future<void> stopDiscovery() async => calls.add('stopDiscovery');

  @override
  Future<void> pairAndConnect(String address) async =>
      calls.add('pairAndConnect:$address');

  @override
  Future<void> connect(String address) async => calls.add('connect:$address');

  @override
  Future<void> disconnect(String address) async =>
      calls.add('disconnect:$address');

  @override
  Future<void> remove(String address) async => calls.add('remove:$address');

  @override
  Future<void> dispose() async => _controller.close();
}

void main() {
  test('a connected Bluetooth controller is in both lists', () {
    const inputPad = InputDeviceInfo(
      eventPath: '/dev/input/event12',
      name: 'Xbox Wireless Controller',
      isGamepad: true,
    );
    const btConnected = BluetoothDevice(
      address: '11:22:33:44:55:66',
      name: 'Xbox Wireless Controller',
      paired: true,
      connected: true,
      isGamepad: true,
    );
    const btPaired = BluetoothDevice(
      address: 'AA:BB:CC:DD:EE:FF',
      name: '8BitDo Pro 2',
      paired: true,
      isGamepad: true,
    );

    final items = buildControllersItems(
      devices: const [inputPad],
      bluetooth: const BluetoothReady(
        devices: [btConnected, btPaired],
        scanning: false,
      ),
    );

    expect(items, [
      const ConnectedControllerItem(inputPad, bluetooth: btConnected),
      const BluetoothActionItem(),
      const BluetoothDeviceItem(btConnected),
      const BluetoothDeviceItem(btPaired),
    ]);
  });

  test(
    'navigation moves across connected controllers and Bluetooth items',
    () async {
      final input = ManualInputService();
      await input.start([]);
      final bt = _FakeBluetoothPort()..current = const BluetoothPoweredOff();
      const pad = InputDeviceInfo(
        eventPath: 'manual:one',
        name: 'Built-in Pad',
        isGamepad: true,
      );
      input.setDevices(const [pad]);
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          bluetoothPortProvider.overrideWithValue(bt),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await input.dispose();
      });

      final sub1 = container.listen(inputDevicesProvider, (_, __) {});
      final sub2 = container.listen(bluetoothStateProvider, (_, __) {});
      addTearDown(sub1.close);
      addTearDown(sub2.close);
      await container.read(inputDevicesProvider.future);
      await Future<void>.delayed(Duration.zero);

      final nav = container.read(controllersNavigationProvider.notifier);
      expect(nav.currentItem(), const ConnectedControllerItem(pad));
      expect(nav.down(), isTrue);
      expect(nav.currentItem(), const BluetoothActionItem());
      expect(nav.down(), isFalse);

      bt.emit(
        const BluetoothReady(
          devices: [
            BluetoothDevice(
              address: 'AA:BB:CC:DD:EE:FF',
              name: 'DualSense',
              isGamepad: true,
            ),
          ],
          scanning: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(nav.down(), isTrue);
      expect(nav.currentItem(), isA<BluetoothDeviceItem>());

      bt.emit(const BluetoothUnavailable());
      await Future<void>.delayed(Duration.zero);
      expect(container.read(controllersNavigationProvider).selectedIndex, 0);
      expect(nav.currentItem(), const ConnectedControllerItem(pad));
    },
  );

  group('two columns next to each other', () {
    const pads = [
      InputDeviceInfo(eventPath: 'manual:a', name: 'A', isGamepad: true),
      InputDeviceInfo(eventPath: 'manual:b', name: 'B', isGamepad: true),
    ];
    const near = BluetoothDevice(address: 'AA', name: 'Near', isGamepad: true);
    const far = BluetoothDevice(address: 'BB', name: 'Far', isGamepad: true);
    const other = BluetoothDevice(address: 'CC', name: 'C', isGamepad: true);

    Future<(ProviderContainer, ControllersNavigationNotifier)> open(
      List<InputDeviceInfo> devices,
      BluetoothState bluetooth,
    ) async {
      final input = ManualInputService();
      await input.start([]);
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          bluetoothPortProvider.overrideWithValue(
            _FakeBluetoothPort()..current = bluetooth,
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await input.dispose();
      });
      input.setDevices(devices);
      final subscription = container.listen(
        controllersNavigationProvider,
        (_, _) {},
      );
      addTearDown(subscription.close);
      await pumpEventQueue();
      final nav = container.read(controllersNavigationProvider.notifier)
        ..setSideBySide(value: true);
      return (container, nav);
    }

    test('left and right cross over, up and down stay in the column', () async {
      final (container, nav) = await open(
        pads,
        const BluetoothReady(devices: [near, far, other], scanning: false),
      );
      expect(nav.currentItem(), ConnectedControllerItem(pads[0]));
      expect(nav.left(), isFalse);
      expect(nav.right(), isTrue);
      expect(nav.currentItem(), const BluetoothDeviceItem(near));
      expect(nav.right(), isFalse);
      expect(nav.up(), isTrue);
      expect(nav.currentItem(), const BluetoothActionItem());
      expect(nav.up(), isFalse);
      expect(nav.left(), isTrue);
      expect(nav.currentItem(), ConnectedControllerItem(pads[0]));

      // Same height on both sides, the last entry of a shorter column.
      expect(nav.down(), isTrue);
      expect(nav.down(), isFalse);
      expect(nav.right(), isTrue);
      expect(nav.currentItem(), const BluetoothDeviceItem(far));
      expect(nav.down(), isTrue);
      expect(nav.down(), isFalse);
      expect(nav.left(), isTrue);
      expect(nav.currentItem(), ConnectedControllerItem(pads[1]));

      // One under the other: a single list again.
      nav.setSideBySide(value: false);
      expect(nav.right(), isFalse);
      expect(nav.down(), isTrue);
      expect(nav.currentItem(), const BluetoothActionItem());
      expect(container.read(controllersNavigationProvider).selectedIndex, 2);
    });

    test('right reaches the button when there is no device', () async {
      final (_, nav) = await open(pads, const BluetoothPoweredOff());
      expect(nav.down(), isTrue);
      expect(nav.right(), isTrue);
      expect(nav.currentItem(), const BluetoothActionItem());
      // Back to the controller it came from, not to the first one.
      expect(nav.left(), isTrue);
      expect(nav.currentItem(), ConnectedControllerItem(pads[1]));
    });

    test('no way across an empty column', () async {
      final (_, alone) = await open(const [], const BluetoothPoweredOff());
      expect(alone.currentItem(), const BluetoothActionItem());
      expect(alone.left(), isFalse);
      final (_, wired) = await open(pads, const BluetoothUnavailable());
      expect(wired.right(), isFalse);
    });

    testWidgets('the page tells how its columns are laid out', (tester) async {
      final told = <bool>[];
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final size in const [Size(1920, 1080), Size(700, 1080)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            home: LauncherScope(
              theme: LauncherTheme(accent: Colors.cyan),
              strings: const AppStrings('en'),
              assetsRoot: '',
              child: ControllersPage(
                fixedStatus: const SettingsBarStatus(),
                devices: pads,
                bluetoothState: const BluetoothPoweredOff(),
                onSideBySide: told.add,
              ),
            ),
          ),
        );
        await tester.pump();
      }
      expect(told, [true, false]);
    });
  });

  test(
    'the cursor stays on its device when the list is sorted again',
    () async {
      final input = ManualInputService();
      await input.start([]);
      const near = BluetoothDevice(
        address: 'AA',
        name: 'Near',
        isGamepad: true,
      );
      const other = BluetoothDevice(
        address: 'BB',
        name: 'Far',
        isGamepad: true,
      );
      final bt = _FakeBluetoothPort()
        ..current = const BluetoothReady(
          devices: [near, other],
          scanning: true,
        );
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          bluetoothPortProvider.overrideWithValue(bt),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await input.dispose();
      });
      final subscription = container.listen(
        controllersNavigationProvider,
        (_, _) {},
      );
      addTearDown(subscription.close);
      await Future<void>.delayed(Duration.zero);
      final nav = container.read(controllersNavigationProvider.notifier);
      expect(nav.down(), isTrue);
      expect(nav.currentItem(), const BluetoothDeviceItem(near));

      // The other one gets paired and passes ahead.
      final paired = other.copyWith(paired: true);
      bt.emit(BluetoothReady(devices: [paired, near], scanning: true));
      await Future<void>.delayed(Duration.zero);
      expect(nav.currentItem(), const BluetoothDeviceItem(near));

      // Connected: it joins the controllers, the cursor stays on its card.
      final connected = near.copyWith(paired: true, connected: true);
      input.setDevices(const [
        InputDeviceInfo(eventPath: 'manual:a', name: 'Near', isGamepad: true),
      ]);
      bt.emit(BluetoothReady(devices: [connected, paired], scanning: true));
      await Future<void>.delayed(Duration.zero);
      expect(nav.currentItem(), BluetoothDeviceItem(connected));
      input.setDevices(const []);

      // Gone: the cursor keeps its place, on what is left.
      bt.emit(BluetoothReady(devices: [paired], scanning: true));
      await Future<void>.delayed(Duration.zero);
      expect(nav.currentItem(), BluetoothDeviceItem(paired));
    },
  );

  testWidgets('hides Bluetooth section when BluetoothUnavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherScope(
          theme: LauncherTheme(accent: Colors.cyan),
          strings: const AppStrings('en'),
          assetsRoot: '',
          child: const ControllersPage(
            fixedStatus: SettingsBarStatus(),
            devices: [
              InputDeviceInfo(
                eventPath: 'manual:pad',
                name: 'Test Controller',
                isGamepad: true,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Test Controller'), findsOneWidget);
    expect(find.byKey(const Key('bluetooth-action-card')), findsNothing);
    expect(find.text('Search for controllers'), findsNothing);
  });

  testWidgets('shows Turn on Bluetooth when BluetoothPoweredOff', (
    tester,
  ) async {
    final touched = <TouchTarget>[];
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherScope(
          theme: LauncherTheme(accent: Colors.cyan),
          strings: const AppStrings('en'),
          assetsRoot: '',
          child: TouchInput(
            onTouch: touched.add,
            child: const ControllersPage(
              fixedStatus: SettingsBarStatus(),
              devices: [],
              bluetoothState: BluetoothPoweredOff(),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Turn on Bluetooth'), findsWidgets);
    await tester.tap(find.byKey(const Key('bluetooth-action-card')));
    expect(touched, [
      const TouchItem(TouchArea.controllers, ControllersTouch(0, NavKey.a)),
    ]);
  });

  test(
    'buildControllersItems groups detachable Joy-Con batteries under builtin controller',
    () {
      const builtin = InputDeviceInfo(
        eventPath: 'inputplumber:CompositeDevice0',
        name: 'Legion Go',
        isGamepad: true,
        origin: InputDeviceOrigin.builtin,
        virtualTarget: 'ds5',
      );
      const externalPad = InputDeviceInfo(
        eventPath: '/dev/input/event20',
        name: '8BitDo Pro 2',
        isGamepad: true,
      );
      const leftJoyCon = ControllerBattery(
        name: legionGoLeftControllerName,
        percent: 98,
        charging: true,
        docked: true,
        side: ControllerSide.left,
      );
      const rightJoyCon = ControllerBattery(
        name: legionGoRightControllerName,
        percent: 72,
        side: ControllerSide.right,
      );

      final items = buildControllersItems(
        devices: const [builtin, externalPad],
        bluetooth: const BluetoothUnavailable(),
        unmatchedBatteries: const [leftJoyCon, rightJoyCon],
      );

      expect(items, const [
        ConnectedControllerItem(
          builtin,
          detachableBatteries: [leftJoyCon, rightJoyCon],
        ),
        ConnectedControllerItem(externalPad),
      ]);
    },
  );

  testWidgets(
    'ControllersPage displays builtin emulation badge and nested Joy-Cons',
    (tester) async {
      const builtin = InputDeviceInfo(
        eventPath: 'inputplumber:CompositeDevice0',
        name: 'Legion Go',
        isGamepad: true,
        origin: InputDeviceOrigin.builtin,
        virtualTarget: 'ds5',
      );
      const leftJoyCon = ControllerBattery(
        name: legionGoLeftControllerName,
        percent: 98,
        charging: true,
        docked: true,
        side: ControllerSide.left,
      );
      const rightJoyCon = ControllerBattery(
        name: legionGoRightControllerName,
        percent: 72,
        side: ControllerSide.right,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: Colors.cyan),
            strings: const AppStrings('en'),
            assetsRoot: '',
            child: const ControllersPage(
              fixedStatus: SettingsBarStatus(),
              devices: [builtin],
              unmatchedBatteries: [leftJoyCon, rightJoyCon],
            ),
          ),
        ),
      );

      expect(find.text('Legion Go'), findsOneWidget);
      // The controller the games see, beside how this one is connected.
      expect(find.text('DualSense'), findsOneWidget);
      expect(find.text('Built-in controller'), findsOneWidget);
      expect(find.text('Left controller'), findsOneWidget);
      expect(find.text('Right controller · Wireless'), findsOneWidget);
      // Must not be duplicated as standalone unmatched cards.
      expect(find.text(legionGoLeftControllerName), findsNothing);
      expect(find.text(legionGoRightControllerName), findsNothing);
    },
  );
}
