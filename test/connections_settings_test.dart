// Settings › Connections and the WireGuard row of the quick menu, driven by
// the controller through the shell, on fake ports.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_port.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/application/linux_game_library.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/phone_import_port.dart';
import 'package:switch_launcher/src/features/network/application/wifi_port.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_config.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_port.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/settings/application/phone_import_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/phone_import_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/features/settings/presentation/phone_import_dialogs.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

import 'support/wireguard_samples.dart';

/// A port's stream: the current value, then each new one.
class _Live<T> {
  _Live(this._value) {
    addTearDown(_changes.close);
  }

  final _changes = StreamController<T>.broadcast();
  T _value;

  T get value => _value;
  set value(T next) {
    _value = next;
    _changes.add(next);
  }

  bool get isFollowed => _changes.hasListener;

  Stream<T> watch() async* {
    yield _value;
    yield* _changes.stream;
  }
}

class _Wifi implements WifiPort {
  final live = _Live<WifiState>(const WifiReady([]));
  final List<String> calls = [];
  NetworkException? failure;

  @override
  Stream<WifiState> watch() => live.watch();

  Future<void> _do(String call) async {
    calls.add(call);
    if (failure case final failure?) throw failure;
  }

  final details = _Live(const WifiDetails());

  @override
  Stream<WifiDetails> watchDetails(String ssid) => details.watch();

  @override
  Future<void> scan() => _do('scan');
  @override
  Future<void> connect(String ssid, {String? password}) =>
      _do('connect $ssid $password');
  @override
  Future<void> disconnect(String ssid) => _do('disconnect $ssid');
  @override
  Future<void> forget(String ssid) => _do('forget $ssid');
  @override
  Future<void> setBand(String ssid, WifiBand band) =>
      _do('band $ssid ${band.name}');
  @override
  Future<void> setStays(String ssid, {required bool stays}) =>
      _do('stays $ssid $stays');
  @override
  Future<void> setAutoConnect(String ssid, {required bool on}) =>
      _do('auto $ssid $on');
  @override
  Future<void> reconnect(String ssid) => _do('reconnect $ssid');
  @override
  Future<void> dispose() async {}
}

class _WireGuard implements WireGuardPort {
  final live = _Live<WireGuardState>(const WireGuardReady([]));
  final List<String> calls = [];
  NetworkException? failure;

  void _link(String id, ConnectionLink link) => live.value = WireGuardReady([
    for (final t in live.value.tunnels)
      if (t.id == id) t.withLink(link) else t,
  ]);

  @override
  Stream<WireGuardState> watch() => live.watch();
  @override
  Future<void> connect(String id) async {
    calls.add('connect $id');
    if (failure case final failure?) throw failure;
    _link(id, ConnectionLink.connected);
  }

  @override
  Future<void> disconnect(String id) async {
    calls.add('disconnect $id');
    _link(id, ConnectionLink.disconnected);
  }

  @override
  Future<void> importConfig(String path) async => calls.add('import $path');
  @override
  Future<void> addTunnel(WireGuardConfig config) async {
    calls.add('add ${config.name}');
    if (failure case final failure?) throw failure;
  }

  @override
  Future<void> forget(String id) async => calls.add('forget $id');
  @override
  Future<void> dispose() async {}
}

class _Phone implements PhoneImportPort {
  /// Answers as long as the page is up.
  PhoneSubmit? submit;
  NetworkException? failure;

  @override
  Stream<String> open({
    required PhoneImportTexts texts,
    required PhoneSubmit submit,
  }) {
    late final StreamController<String> links;
    links = StreamController(
      onListen: () {
        if (failure case final failure?) return links.addError(failure);
        this.submit = submit;
        links.add('http://192.0.2.1:4000/code');
      },
      onCancel: () {
        this.submit = null;
        unawaited(links.close());
      },
    );
    return links.stream;
  }
}

class _Bluetooth extends UnsupportedBluetooth {
  _Bluetooth();

  final live = _Live<BluetoothState>(const BluetoothPoweredOff());
  final List<String> calls = [];

  @override
  Stream<BluetoothState> watch() => live.watch();
  @override
  Future<void> setPowered({required bool powered}) async =>
      calls.add('power $powered');
  @override
  Future<void> startDiscovery() async => calls.add('scan');
  @override
  Future<void> connect(String address) async => calls.add('connect $address');
  @override
  Future<void> remove(String address) async => calls.add('forget $address');
}

class _Radios extends UnsupportedConnectivity {
  _Radios();

  final live = _Live(const ConnectivityStatus(wifi: true, bluetooth: true));

  @override
  Future<ConnectivityStatus> read() async => live.value;
  @override
  Stream<ConnectivityStatus> watch() => live.watch();
  @override
  Future<void> setWifi({required bool on}) async =>
      live.value = live.value.copyWith(wifi: on);
  @override
  Future<void> setBluetooth({required bool on}) async =>
      live.value = live.value.copyWith(bluetooth: on);
  @override
  Future<void> setAirplaneMode({required bool on}) async =>
      live.value = ConnectivityStatus(wifi: !on, bluetooth: !on);
}

class _Library extends LinuxGameLibrary {
  _Library() : super(environment: const {});

  @override
  Future<List<String>> roots() async => ['/home'];
  @override
  Future<List<String>> subfolders(String folder, {bool hidden = false}) async =>
      const [];
  @override
  Future<List<String>> wireGuardConfigs(String folder) async => [
    '/home/wg.conf',
  ];
}

const _home = WifiNetwork(ssid: 'Home', saved: true);
const _cafe = WifiNetwork(ssid: 'Cafe', security: WifiSecurity.open);
const _next = WifiNetwork(ssid: 'Next');
const _uni = WifiNetwork(ssid: 'Uni', security: WifiSecurity.unsupported);

class _Harness {
  final wifi = _Wifi();
  final wireGuard = _WireGuard();
  final phone = _Phone();
  final bluetooth = _Bluetooth();
  final radios = _Radios();
  late final ProviderContainer container;
  late final ShellController shell;

  Future<void> start() async {
    final input = ManualInputService();
    await input.start([]);
    container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(null),
        compositorWarningProvider.overrideWithValue(null),
        wifiPortProvider.overrideWithValue(wifi),
        wireGuardPortProvider.overrideWithValue(wireGuard),
        phoneImportPortProvider.overrideWithValue(phone),
        bluetoothPortProvider.overrideWithValue(bluetooth),
        connectivityPortProvider.overrideWithValue(radios),
        gameLibraryPortProvider.overrideWithValue(_Library()),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await input.dispose();
    });
    shell = container.read(shellControllerProvider.notifier);
  }

  /// Settings on its Connections category, as the page keeps it.
  Future<void> openSettings() async {
    shell.openSettings();
    expect(container.read(shellControllerProvider), ShellMode.settings);
    container
      ..listen(settingsViewProvider, (_, _) {})
      ..listen(settingsHintsProvider, (_, _) {});
    final category = kSettingsSchema.indexWhere(
      (c) => c.title == 'Connections',
    );
    container.read(settingsNavProvider.notifier).selectCategory(category);
    await press([NavKey.a]);
  }

  Future<void> openList(ConnectionList list) async {
    await openSettings();
    container
        .read(settingsNavProvider.notifier)
        .selectRow(
          nav.category.rows.indexWhere(
            (r) =>
                r.action ==
                switch (list) {
                  ConnectionList.wifi => SettingsRowAction.openWifiNetworks,
                  ConnectionList.bluetooth =>
                    SettingsRowAction.openBluetoothDevices,
                  ConnectionList.wireGuard => SettingsRowAction.openWireGuard,
                },
          ),
        );
    container.listen(connectionCursorProvider(list), (_, _) {});
    await press([NavKey.a]);
    expect(nav.subPage, isA<ConnectionsSubPage>());
  }

  Future<void> press(List<NavKey> keys) async {
    for (final key in keys) {
      shell.navigate(key);
      await pumpEventQueue();
    }
  }

  /// Along each line and down the page until the row [label].
  Future<void> goTo(String label) async {
    for (var i = 0; i < 40 && nav.row?.label != label; i++) {
      final row = nav.rowIndex;
      await press([NavKey.right]);
      if (nav.rowIndex == row) await press([NavKey.down]);
    }
    expect(nav.row?.label, label);
  }

  SettingsNavState get nav => container.read(settingsNavProvider);
  SettingsView get view => container.read(settingsViewProvider);
  String? get toast => container.read(toastProvider)?.message;
  List<String> get hints => [
    for (final hint in container.read(settingsHintsProvider))
      '${hint.button} ${hint.label}',
  ];

  Future<void> type(String text) async {
    container
        .read(textEntryProvider.notifier)
        .edit((k) => TextKeyboardModel(text: text, maxLength: k.maxLength));
    container.read(textEntryProvider.notifier).submit();
    await pumpEventQueue();
  }
}

const _en = AppStrings('en');

void main() {
  late _Harness h;
  setUp(() async {
    h = _Harness();
    await h.start();
  });

  group('switches', () {
    test('A flips the radio of the machine, seen again from there', () async {
      await h.openSettings();
      final wifi = h.nav.row!;
      expect(wifi.label, 'Wi-Fi');
      expect(wifi.switchState(h.view, const Settings()), isTrue);
      await h.press([NavKey.a]);
      expect(h.radios.live.value.wifi, isFalse);
      expect(wifi.switchState(h.view, const Settings()), isFalse);
    });

    test('a machine without a radio says so instead of a switch', () async {
      h.radios.live.value = ConnectivityStatus.unavailable;
      await h.openSettings();
      final row = h.nav.row!;
      expect(row.switchState(h.view, const Settings()), isNull);
      expect(row.value!(h.view, const Settings(), _en), 'Unavailable');
    });

    test('nothing is followed once Settings is closed', () async {
      final view = h.container.listen(settingsViewProvider, (_, _) {});
      await pumpEventQueue();
      expect(h.wifi.live.isFollowed, isTrue);
      expect(h.wireGuard.live.isFollowed, isTrue);
      view.close();
      await pumpEventQueue();
      expect(h.wifi.live.isFollowed, isFalse);
      expect(h.wireGuard.live.isFollowed, isFalse);
      expect(h.radios.live.isFollowed, isFalse);
    });
  });

  group('the page itself', () {
    const used = WifiNetwork(
      ssid: 'Home',
      saved: true,
      link: ConnectionLink.connected,
    );
    const work = WifiNetwork(ssid: 'Work', saved: true);

    Future<void> open() async {
      h.wifi.live.value = const WifiReady([used, work, _cafe]);
      await h.openSettings();
      h.container.listen(connectionsHubCursorProvider, (_, _) {});
      await pumpEventQueue();
      h.wifi.calls.clear();
    }

    ConnectionEntry? held() =>
        h.container.read(connectionsHubProvider)[h.nav.row!.slot!];

    test('A on the network in use opens its page, B comes back', () async {
      await open();
      await h.goTo('Network in use');
      expect(h.hints, ['A Details', 'Y Forget', 'B Back']);
      await h.press([NavKey.a]);
      expect(h.nav.subPage, isA<WifiNetworkSubPage>());
      expect(h.wifi.calls, isEmpty, reason: 'nothing is cut');
      await h.press([NavKey.b]);
      expect(h.nav.subPage, isNull);
      expect(h.nav.row!.label, 'Network in use');
    });

    test('A connects to the framed network, X opens it, Y forgets', () async {
      await open();
      await h.goTo('Nearby network 0');
      expect(h.hints, ['A Connect', 'X Details', 'Y Forget', 'B Back']);
      await h.press([NavKey.a]);
      expect(h.wifi.calls, ['connect Work null']);
      await h.press([NavKey.y, NavKey.down, NavKey.a]);
      expect(h.wifi.calls.last, 'forget Work');
      await h.press([NavKey.x]);
      expect(h.nav.subPage, isA<WifiNetworkSubPage>());
      await h.press([NavKey.b, NavKey.down, NavKey.a]);
      expect(h.wifi.calls.last, 'connect Cafe null');
    });

    test('the cursor follows its network, and skips empty places', () async {
      await open();
      await h.goTo('Nearby network 1');
      expect((held()! as WifiEntry).network.ssid, 'Cafe');
      h.wifi.live.value = const WifiReady([used, _cafe]);
      await pumpEventQueue();
      expect(h.nav.row!.label, 'Nearby network 0');
      expect((held()! as WifiEntry).network.ssid, 'Cafe');
      await h.press([NavKey.down]);
      expect(h.nav.row!.label, 'WireGuard');
      await h.press([NavKey.up]);
      h.wifi.live.value = const WifiOff();
      await pumpEventQueue();
      expect(h.nav.row, isNotNull);
      expect(h.nav.row!.slot, isNull);
    });

    test('Refresh searches', () async {
      await open();
      await h.goTo('Refresh');
      await h.press([NavKey.a]);
      expect(h.wifi.calls, ['scan']);
    });

    test('Bluetooth devices connect from here', () async {
      h.bluetooth.live.value = const BluetoothReady(
        scanning: false,
        devices: [BluetoothDevice(address: 'AA', name: 'Pad', paired: true)],
      );
      await open();
      await h.goTo('Bluetooth device 0');
      await h.press([NavKey.a]);
      expect(h.bluetooth.calls, ['connect AA']);
    });

    test('tiles side by side are walked with left and right', () async {
      await open();
      expect(h.nav.row!.label, 'Wi-Fi');
      await h.press([NavKey.right]);
      expect(h.nav.row!.label, 'Bluetooth');
      await h.press([NavKey.right, NavKey.right]);
      expect(h.nav.row!.label, 'Airplane mode');
      await h.press([NavKey.left]);
      expect(h.nav.row!.label, 'Bluetooth');

      // Down leaves the line, up comes back to the same tile.
      await h.press([NavKey.down]);
      expect(h.nav.row!.label, 'Refresh');
      await h.press([NavKey.up]);
      expect(h.nav.row!.label, 'Bluetooth');
      // Left of the first tile, the sidebar as anywhere else.
      await h.press([NavKey.left, NavKey.left]);
      expect(h.nav.onContent, isFalse);
    });

    test('airplane mode asks for a second press, then a single one', () async {
      await open();
      await h.goTo('Airplane mode');
      await h.press([NavKey.a]);
      expect(h.radios.live.value.airplane, isFalse);
      expect(h.toast, startsWith('Press A again to enable Airplane mode'));
      await h.press([NavKey.a]);
      expect(h.radios.live.value.airplane, isTrue);
      await h.press([NavKey.a]);
      expect(h.radios.live.value.airplane, isFalse);
    });

    test('airplane mode is greyed on a machine without it', () async {
      h.radios.live.value = ConnectivityStatus.unavailable;
      await open();
      await h.goTo('Airplane mode');
      await h.press([NavKey.a, NavKey.a]);
      expect(h.radios.live.value, ConnectivityStatus.unavailable);
      expect(h.nav.row!.unavailable!(h.view), 'Unavailable');
    });

    test('one tunnel gives way to the other', () async {
      h.wireGuard.live.value = const WireGuardReady([
        WireGuardTunnel(id: 'a', name: 'home', link: ConnectionLink.connected),
        WireGuardTunnel(id: 'b', name: 'work'),
      ]);
      await open();
      await h.goTo('WireGuard');
      await h.press([NavKey.a, NavKey.right, NavKey.a]);
      expect(h.wireGuard.calls, ['disconnect a', 'connect b']);
      expect(h.toast, 'Connected to “work”');
      await h.press([NavKey.a, NavKey.left, NavKey.b]);
      expect(h.wireGuard.calls, hasLength(2), reason: 'cancelled');
      await h.press([NavKey.a, NavKey.left, NavKey.left, NavKey.a]);
      expect(h.wireGuard.calls.last, 'disconnect b');
    });

    test('no tunnel: the row says so and does nothing', () async {
      await open();
      await h.goTo('WireGuard');
      expect(h.nav.row!.unavailable!(h.view), 'No tunnel set up');
      await h.press([NavKey.a]);
      expect(h.nav.editValue, isNull);
    });
  });

  test('resetting the interface asks first, from the controller', () async {
    h.shell.openSettings();
    h.container.listen(settingsViewProvider, (_, _) {});
    h.container
        .read(settingsNavProvider.notifier)
        .selectCategory(kSettingsSchema.indexWhere((c) => c.title == 'System'));
    await h.press([NavKey.a]);
    await h.goTo('Reset launcher settings');
    await h.press([NavKey.a]);
    expect(
      h.container.read(modalProvider),
      isA<RemoveConfirmState>().having(
        (s) => s.target,
        'target',
        RemoveTarget.interfaceSettings,
      ),
    );
    await h.press([NavKey.a]);
    expect(h.container.read(modalProvider), isNull);
    expect(h.toast, isNull, reason: 'cancel comes first');
  });

  group('Wi-Fi networks', () {
    setUp(
      () => h.wifi.live.value = const WifiReady([_home, _cafe, _next, _uni]),
    );

    test('opening the list searches; a saved network needs nothing', () async {
      await h.openList(ConnectionList.wifi);
      expect(h.wifi.calls, ['scan']);
      expect(h.nav.rowIndex, 0);
      await h.press([NavKey.down]);
      expect(h.hints, ['A Connect', 'X Details', 'Y Forget', 'B Back']);
      await h.press([NavKey.a]);
      expect(h.wifi.calls.last, 'connect Home null');
      expect(h.toast, 'Connected to “Home”');
    });

    test('an open network asks nothing, a secured one its password', () async {
      await h.openList(ConnectionList.wifi);
      await h.press([NavKey.down, NavKey.down, NavKey.a]);
      expect(h.wifi.calls.last, 'connect Cafe null');
      await h.press([NavKey.down, NavKey.a]);
      expect(h.container.read(textEntryProvider), isNotNull);
      await h.type('hunter2hunter2');
      expect(h.wifi.calls.last, 'connect Next hunter2hunter2');
    });

    test('a cancelled or too short password connects nothing', () async {
      await h.openList(ConnectionList.wifi);
      await h.press([NavKey.down, NavKey.down, NavKey.down, NavKey.a]);
      h.container.read(textEntryProvider.notifier).cancel();
      await pumpEventQueue();
      await h.press([NavKey.a]);
      await h.type('short');
      expect(h.wifi.calls, ['scan']);
      expect(h.toast, 'A Wi-Fi password has 8 characters or more');
    });

    test('a network with a login cannot be joined nor forgotten', () async {
      await h.openList(ConnectionList.wifi);
      await h.press([NavKey.down, NavKey.down, NavKey.down, NavKey.down]);
      expect(h.hints, ['B Back']);
      await h.press([NavKey.a, NavKey.y]);
      expect(h.wifi.calls, ['scan']);
      expect(h.container.read(modalProvider), isNull);
    });

    test('a failure is told', () async {
      await h.openList(ConnectionList.wifi);
      h.wifi.failure = const NetworkException(
        'Could not connect to this network',
      );
      await h.press([NavKey.down, NavKey.a]);
      expect(h.toast, 'Could not connect to this network');
    });

    test('Y asks, then forgets', () async {
      await h.openList(ConnectionList.wifi);
      await h.press([NavKey.down, NavKey.y, NavKey.a]);
      expect(h.wifi.calls, ['scan'], reason: 'cancel comes first');
      await h.press([NavKey.y, NavKey.down, NavKey.a]);
      expect(h.wifi.calls.last, 'forget Home');
    });

    group('page of a network', () {
      const used = WifiNetwork(
        ssid: 'Home',
        saved: true,
        link: ConnectionLink.connected,
        bands: {WifiBand.ghz5, WifiBand.ghz6},
      );
      const details = WifiDetails(signalPercent: 80, address: '192.0.2.5');

      WifiPageItem? item() {
        final page = h.container.read(wifiPageProvider('Home'));
        return page?.items.elementAtOrNull(h.nav.rowIndex!);
      }

      Future<void> goTo(WifiPageItem wanted) async {
        for (var i = 0; i < 20 && item() != wanted; i++) {
          await h.press([NavKey.down]);
        }
        expect(item(), wanted);
      }

      Future<void> open() async {
        h.wifi.live.value = const WifiReady([used, _cafe]);
        await h.openList(ConnectionList.wifi);
        h.container.listen(wifiPageCursorProvider('Home'), (_, _) {});
        await h.press([NavKey.down]);
        expect(h.hints, ['A Details', 'Y Forget', 'B Back']);
        await h.press([NavKey.a]);
        expect(h.nav.subPage, isA<WifiNetworkSubPage>());
        expect(h.wifi.calls, ['scan'], reason: 'A no longer disconnects');
      }

      test('A opens the network in use, which it can leave', () async {
        await open();
        expect(h.hints, ['A Disconnect', 'B Back']);
        await h.press([NavKey.a]);
        expect(h.wifi.calls.last, 'disconnect Home');
        await h.press([NavKey.b]);
        expect(h.nav.subPage, isA<ConnectionsSubPage>());
        expect(h.nav.rowIndex, 1);
        await h.press([NavKey.b]);
        expect(h.nav.row!.label, 'Wi-Fi networks');
      });

      test('X opens a saved one, and no other', () async {
        await h.openList(ConnectionList.wifi);
        await h.press([NavKey.x, NavKey.down, NavKey.down, NavKey.x]);
        expect(h.nav.subPage, isA<ConnectionsSubPage>());
        await h.press([NavKey.up, NavKey.x]);
        expect(h.nav.subPage, isA<WifiNetworkSubPage>());
        await h.press([NavKey.a]);
        expect(h.wifi.calls.last, 'connect Home null');
      });

      test('keeps the network on one of its bands', () async {
        await open();
        await h.press([NavKey.down]);
        expect(h.hints, ['A Choose', 'B Back']);
        await h.press([NavKey.a]);
        final choice = h.container.read(modalProvider)! as WifiBandState;
        expect(choice.choices, [
          WifiBand.automatic,
          WifiBand.ghz5,
          WifiBand.ghz6,
        ]);
        await h.press([NavKey.a]);
        expect(h.wifi.calls, ['scan'], reason: 'already automatic');
        await h.press([NavKey.a, NavKey.down, NavKey.b]);
        expect(h.wifi.calls, ['scan'], reason: 'cancelled');
        await h.press([NavKey.a, NavKey.down, NavKey.a]);
        expect(h.wifi.calls.last, 'band Home ghz5');
        expect(h.toast, 'Home: 5 GHz');
        expect(h.container.read(modalProvider), isNull);
        expect(h.nav.subPage, isA<WifiNetworkSubPage>());
      });

      test('stays on its access point, which + explains', () async {
        await open();
        await h.press([NavKey.plus]);
        expect(h.container.read(modalProvider), isNull);
        expect(h.nav.subPage, isA<WifiNetworkSubPage>());
        await h.press([NavKey.down, NavKey.down]);
        expect(h.hints, ['A Change', '+ Help', 'B Back']);
        // − explains too, as in the quick menu and the game configuration.
        await h.press([NavKey.minus]);
        expect(h.container.read(modalProvider), isA<HelpBubbleState>());
        await h.press([NavKey.b, NavKey.plus]);
        final help = h.container.read(modalProvider)! as HelpBubbleState;
        const french = AppStrings('fr');
        for (final text in [help.title, ...help.paragraphs, help.note!]) {
          expect(french.text(text), isNot(text), reason: 'translated');
        }
        await h.press([NavKey.b]);
        expect(h.container.read(modalProvider), isNull);
        await h.press([NavKey.a]);
        expect(h.wifi.calls.last, 'stays Home true');
        expect(h.toast, 'Staying on this access point');
        h.wifi.live.value = const WifiReady([
          WifiNetwork(ssid: 'Home', saved: true, stays: true),
        ]);
        await pumpEventQueue();
        await h.press([NavKey.a]);
        expect(h.wifi.calls.last, 'stays Home false');
      });

      test('forgetting it, once confirmed, goes back to the list', () async {
        await open();
        await goTo(WifiPageItem.forget);
        await h.press([NavKey.a, NavKey.a]);
        expect(h.wifi.calls, ['scan'], reason: 'cancel comes first');
        await h.press([NavKey.a, NavKey.down, NavKey.a]);
        expect(h.wifi.calls.last, 'forget Home');
        h.wifi.live.value = const WifiReady([_cafe, WifiNetwork(ssid: 'Home')]);
        await pumpEventQueue();
        expect(h.nav.subPage, isA<ConnectionsSubPage>());
        expect(h.nav.rowIndex, 2, reason: 'where the network went');
      });

      test('out of range, it closes what was asked about it', () async {
        await open();
        await h.press([NavKey.down, NavKey.a]);
        h.wifi.live.value = const WifiOff();
        await pumpEventQueue();
        expect(h.container.read(modalProvider), isNull);
        expect(h.nav.subPage, isA<ConnectionsSubPage>());
        expect(h.nav.rowIndex, 0);
      });

      test('the readings do nothing, and keep the cursor', () async {
        h.wifi.details.value = details;
        await open();
        await goTo(WifiPageItem.address);
        expect(h.hints, ['B Back']);
        await h.press([NavKey.a, NavKey.x, NavKey.y]);
        expect(h.wifi.calls, ['scan']);
        h.wifi.details.value = const WifiDetails(
          signalPercent: 70,
          speedMbps: 866,
          address: '192.0.2.5',
        );
        await pumpEventQueue();
        expect(item(), WifiPageItem.address);
        h.wifi.details.value = const WifiDetails();
        await pumpEventQueue();
        // Its row is gone: the nearest one.
        expect(item(), isNotNull);
      });

      test('joined by itself or not, as its profile says', () async {
        await open();
        await goTo(WifiPageItem.autoConnect);
        expect(h.hints, ['A Change', 'B Back']);
        await h.press([NavKey.a]);
        expect(h.wifi.calls.last, 'auto Home false');
        h.wifi.live.value = const WifiReady([
          WifiNetwork(ssid: 'Home', saved: true, autoConnect: false),
        ]);
        await pumpEventQueue();
        await goTo(WifiPageItem.autoConnect);
        await h.press([NavKey.a]);
        expect(h.wifi.calls.last, 'auto Home true');
      });

      test('reassociates without cutting it, only when in use', () async {
        await open();
        await goTo(WifiPageItem.reconnect);
        await h.press([NavKey.a]);
        expect(h.wifi.calls, ['scan', 'reconnect Home']);
        h.wifi.live.value = const WifiReady([_home]);
        await pumpEventQueue();
        expect(item(), WifiPageItem.reconnect);
        await h.press([NavKey.a]);
        expect(h.wifi.calls, ['scan', 'reconnect Home'], reason: 'greyed');
      });

      test('unfolds the explanation, folded again next time', () async {
        await open();
        await goTo(WifiPageItem.help);
        expect(h.hints, ['A Show', 'B Back']);
        await h.press([NavKey.a]);
        expect(h.container.read(wifiHelpOpenProvider), isTrue);
        expect(h.hints, ['A Hide', 'B Back']);
        await h.press([NavKey.b, NavKey.a]);
        expect(h.container.read(wifiHelpOpenProvider), isFalse);
      });

      test('no band to choose with an adapter of a single one', () {
        const one = WifiNetwork(
          ssid: 'One',
          saved: true,
          bands: {WifiBand.ghz2},
        );
        expect(const WifiPage(one).items, [
          WifiPageItem.link,
          WifiPageItem.stays,
          WifiPageItem.help,
          WifiPageItem.autoConnect,
          WifiPageItem.reconnect,
          WifiPageItem.forget,
        ]);
        // An imposed band can always be lifted.
        const kept = WifiNetwork(ssid: 'One', saved: true, band: WifiBand.ghz5);
        expect(const WifiPage(kept).items, contains(WifiPageItem.band));
      });
    });

    test('the cursor follows its network, not its place', () async {
      await h.openList(ConnectionList.wifi);
      await h.press([NavKey.down, NavKey.down, NavKey.down]);
      h.wifi.live.value = const WifiReady([_home, _next]);
      await pumpEventQueue();
      expect(h.nav.rowIndex, 2);
      h.wifi.live.value = const WifiReady([_home]);
      await pumpEventQueue();
      expect(h.nav.rowIndex, 1, reason: 'gone: the nearest row');
      h.wifi.live.value = const WifiUnavailable();
      await pumpEventQueue();
      expect(h.nav.rowIndex, 0);
      await h.press([NavKey.a, NavKey.b]);
      expect(h.nav.subPage, isNull);
      expect(h.nav.row!.label, 'Wi-Fi networks');
    });

    test('turned off, its only row turns it on', () async {
      h.radios.live.value = const ConnectivityStatus(wifi: false);
      h.wifi.live.value = const WifiOff();
      await h.openList(ConnectionList.wifi);
      expect(h.wifi.calls, isEmpty);
      await h.press([NavKey.a]);
      expect(h.radios.live.value.wifi, isTrue);
    });
  });

  group('Bluetooth devices', () {
    test('powers the adapter, or lifts the block that keeps it off', () async {
      await h.openList(ConnectionList.bluetooth);
      await h.press([NavKey.a]);
      expect(h.bluetooth.calls, ['power true']);
      h.radios.live.value = const ConnectivityStatus(bluetooth: false);
      await h.press([NavKey.a]);
      expect(h.bluetooth.calls, ['power true']);
      expect(h.radios.live.value.bluetooth, isTrue);
    });

    test('searches, connects and forgets', () async {
      h.bluetooth.live.value = const BluetoothReady(
        scanning: false,
        devices: [
          BluetoothDevice(address: 'AA', name: 'Headset', paired: true),
        ],
      );
      await h.openList(ConnectionList.bluetooth);
      await h.press([NavKey.a, NavKey.down, NavKey.a]);
      expect(h.bluetooth.calls, ['scan', 'connect AA']);
      expect(h.toast, 'Device connected');
      await h.press([NavKey.y, NavKey.down, NavKey.a]);
      expect(h.bluetooth.calls.last, 'forget AA');
    });
  });

  group('WireGuard', () {
    const both = WireGuardReady([
      WireGuardTunnel(id: 'a', name: 'home'),
      WireGuardTunnel(id: 'b', name: 'work'),
    ]);

    test('imports the file picked in the browser', () async {
      await h.openList(ConnectionList.wireGuard);
      await h.press([NavKey.a, NavKey.a]);
      expect(h.container.read(filePanelProvider)!.files, ['/home/wg.conf']);
      await h.press([NavKey.a]);
      expect(h.wireGuard.calls, ['import /home/wg.conf']);
      expect(h.container.read(filePanelProvider), isNull);
    });

    test('A brings a tunnel up then down, Y removes it', () async {
      h.wireGuard.live.value = both;
      await h.openList(ConnectionList.wireGuard);
      await h.press([NavKey.down, NavKey.down, NavKey.a, NavKey.a]);
      expect(h.wireGuard.calls, ['connect a', 'disconnect a']);
      await h.press([NavKey.y, NavKey.down, NavKey.a]);
      expect(h.wireGuard.calls.last, 'forget a');
    });

    group('from a phone', () {
      /// The dialog watches the link while it is on screen; so does this.
      Future<void> showCode() async {
        await h.openList(ConnectionList.wireGuard);
        await h.press([NavKey.down, NavKey.a]);
        expect(h.container.read(modalProvider), const PhoneImportState());
        final link = h.container.listen(phoneImportLinkProvider, (_, _) {});
        h.container.listen(phoneImportProvider, (_, shown) {
          if (shown == null) link.close();
        });
        await pumpEventQueue();
      }

      test('shows a link, asks, then adds the tunnel', () async {
        await showCode();
        expect(
          h.container.read(phoneImportLinkProvider),
          'http://192.0.2.1:4000/code',
        );
        final reply = h.phone.submit!(name: 'home', config: wireGuardSample);
        expect(reply.accepted, isTrue);
        await pumpEventQueue();
        expect(h.phone.submit, isNull, reason: 'the page is gone');
        expect(h.container.read(modalProvider), isA<TunnelConfirmState>());
        expect(h.wireGuard.calls, isEmpty);
        await h.press([NavKey.down, NavKey.a]);
        expect(h.wireGuard.calls, ['add home']);
        expect(h.toast, 'Tunnel imported');
        expect(h.container.read(modalProvider), isNull);
      });

      test('nothing is added unless the player says so', () async {
        for (final key in [NavKey.a, NavKey.b]) {
          h.container
              .read(modalProvider.notifier)
              .show(
                TunnelConfirmState(
                  WireGuardConfig.parse(name: 'home', text: wireGuardSample),
                ),
              );
          await h.press([key]);
          expect(h.container.read(modalProvider), isNull);
        }
        expect(h.wireGuard.calls, isEmpty);
      });

      test('a refusal is told on the phone, the code stays', () async {
        h.wireGuard.live.value = both;
        await showCode();
        final submit = h.phone.submit!;
        expect(submit(name: 'home', config: 'x').accepted, isFalse);
        expect(submit(name: 'a b', config: wireGuardSample).accepted, isFalse);
        expect(
          submit(name: 'home', config: wireGuardSample).message,
          'A tunnel already has this name',
        );
        await pumpEventQueue();
        expect(h.container.read(modalProvider), const PhoneImportState());
      });

      test('B closes the page; what comes late is refused', () async {
        await showCode();
        final submit = h.phone.submit!;
        await h.press([NavKey.b]);
        expect(h.phone.submit, isNull);
        expect(submit(name: 'home', config: wireGuardSample).accepted, isFalse);
        expect(h.container.read(modalProvider), isNull);
      });

      test('a page that cannot open says why', () async {
        h.phone.failure = const NetworkException(
          'Connect this machine to your network first',
        );
        await showCode();
        expect(h.container.read(modalProvider), isNull);
        expect(h.toast, 'Connect this machine to your network first');
      });

      test('the link expires', () {
        fakeAsync((async) {
          final phone = _Phone();
          final container = ProviderContainer(
            overrides: [phoneImportPortProvider.overrideWithValue(phone)],
          );
          container.read(modalProvider.notifier).show(const PhoneImportState());
          container.listen(phoneImportLinkProvider, (_, _) {});
          async.elapse(phoneImportLifetime - const Duration(seconds: 1));
          expect(container.read(modalProvider), isNotNull);
          async.elapse(const Duration(seconds: 1));
          expect(container.read(modalProvider), isNull);
          expect(
            container.read(toastProvider)?.message,
            'The link has expired',
          );
          container.dispose();
          async.flushTimers();
          expect(phone.submit, isNull);
        });
      });
    });

    Future<void> openQuickMenu() async {
      h.container.listen(wireGuardFollowerProvider, (_, _) {});
      await pumpEventQueue();
      await h.press([NavKey.quickMenu]);
      final menu = h.container.read(modalProvider)! as QuickMenuState;
      h.container
          .read(modalProvider.notifier)
          .show(menu.at(QuickRow.wireGuard));
    }

    test('quick menu: off, then each tunnel, only one at a time', () async {
      h.wireGuard.live.value = both;
      await openQuickMenu();
      await h.press([NavKey.right, NavKey.right, NavKey.right]);
      expect(h.wireGuard.calls, [
        'connect a',
        'disconnect a',
        'connect b',
        'disconnect b',
      ]);
      await h.press([NavKey.left]);
      expect(h.wireGuard.calls.last, 'connect b');
    });

    test('quick menu: hurried presses never leave two tunnels up', () async {
      h.wireGuard.live.value = both;
      await openQuickMenu();
      h.shell
        ..navigate(NavKey.right)
        ..navigate(NavKey.right)
        ..navigate(NavKey.left)
        ..navigate(NavKey.right);
      await pumpEventQueue();
      final up = h.wireGuard.live.value.tunnels.where((t) => t.isUp);
      expect(up.map((t) => t.name), ['work']);
      expect(h.container.read(wireGuardProvider), h.wireGuard.live.value);
    });

    test('quick menu: a refusal is told', () async {
      h.wireGuard
        ..live.value = both
        ..failure = const NetworkException('Could not connect the tunnel');
      await openQuickMenu();
      await h.press([NavKey.right]);
      expect(h.toast, contains('Could not connect the tunnel'));
      expect(
        h.container.read(wireGuardProvider).tunnels.any((t) => t.isUp),
        isFalse,
      );
    });

    test('quick menu: no tunnel, no row', () async {
      h.container.listen(quickMachineProvider, (_, _) {});
      expect(
        h.container.read(quickMachineProvider).available(QuickRow.wireGuard),
        isFalse,
      );
    });
  });
}
