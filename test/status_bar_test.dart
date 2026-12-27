import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/controllers/application/linux_controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/home/models/status_bar_prefs.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/status_bar.dart';
import 'package:switch_launcher/src/features/network/application/linux_network.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// A fake `/` in a temp directory.
class _Tree {
  _Tree() : root = Directory.systemTemp.createTempSync('status_bar_').path;

  final String root;

  void file(String path, String content) => (File(
    '$root$path',
  )..createSync(recursive: true)).writeAsStringSync(content);

  void dir(String path) => Directory('$root$path').createSync(recursive: true);

  void delete() => Directory(root).deleteSync(recursive: true);

  /// A network interface; [physical] gives it a `device`.
  void iface(
    String name, {
    bool physical = true,
    bool wireless = false,
    String operstate = 'up',
  }) {
    file('/sys/class/net/$name/operstate', operstate);
    if (physical) dir('/sys/class/net/$name/device');
    if (wireless) dir('/sys/class/net/$name/wireless');
  }

  void defaultRoute(String name, {int metric = 100}) => file(
    '/proc/net/route',
    'Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT\n'
        '$name\t00000000\t0101A8C0\t0003\t0\t0\t$metric\t00000000\t0\t0\t0\n'
        '$name\t0001A8C0\t00000000\t0001\t0\t0\t$metric\t00FFFFFF\t0\t0\t0\n',
  );

  /// The kernel's routing trie: a `/32 host LOCAL` line under an address makes
  /// it one of this machine's own.
  void fibTrie(Map<String, List<String>> networks) {
    final networks_ = [
      for (final MapEntry(key: network, value: addresses) in networks.entries)
        ...[
          '     +-- $network 2 0 2',
          '        |-- ${network.split('/').first}',
        ]
        // Every address of the network is listed, the link one first.
        .followedBy([
          '           /32 link BROADCAST',
          for (final address in addresses) ...[
            '        |-- $address',
            '           /32 host LOCAL',
          ],
        ]),
    ];
    file(
      '/proc/net/fib_trie',
      [
        'Main:',
        '  +-- /0 3 0 0',
        '     |-- 0.0.0.0',
        '        /0 universe UNICAST',
        ...networks_,
      ].join('\n'),
    );
  }

  void noRoute() => file(
    '/proc/net/route',
    'Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT\n',
  );
}

const _gamepadKeys = '1000000000000 0 0 0 0'; // bit 0x130, BTN_GAMEPAD
const _keyboardKeys = 'fffffffffffffffe';

void main() {
  group('LinuxNetwork', () {
    late _Tree tree;
    setUp(() => tree = _Tree());
    tearDown(() => tree.delete());

    Future<NetworkStatus> status() => LinuxNetwork(root: tree.root).status();

    test('a default route through a cable is wired', () async {
      tree
        ..iface('lo', physical: false)
        ..iface('enp3s0')
        ..iface('wlp2s0', wireless: true, operstate: 'down')
        ..defaultRoute('enp3s0');
      expect(await status(), const NetworkWired());
    });

    test('Wi-Fi reports its link quality out of 70', () async {
      tree
        ..iface('wlp2s0', wireless: true)
        ..defaultRoute('wlp2s0')
        ..file(
          '/proc/net/wireless',
          'Inter-| sta-|   Quality        |   Discarded packets\n'
              ' face | tus | link level noise |  nwid  crypt   frag\n'
              'wlp2s0: 0000   35.  -70.  -256        0      0      0\n',
        );
      final wireless = await status() as NetworkWireless;
      expect(wireless.signal, closeTo(.5, .001));
      expect(wireless.bars, 2);
    });

    test('phy80211 also marks a wireless interface', () async {
      tree
        ..iface('wlan0')
        ..dir('/sys/class/net/wlan0/phy80211')
        ..defaultRoute('wlan0');
      expect(await status(), const NetworkWireless());
    });

    test('the address is the one on the gateway network', () async {
      tree
        ..iface('enp3s0')
        ..defaultRoute('enp3s0')
        // A container bridge comes first in the trie: it is not the address
        // the machine answers on.
        ..fibTrie({
          '172.17.0.0/16': ['172.17.0.1'],
          '192.168.1.0/24': ['192.168.1.42'],
          '127.0.0.0/8': ['127.0.0.1'],
        });
      expect(await status(), const NetworkWired(address: '192.168.1.42'));
    });

    test('without a trie the address stays unknown', () async {
      tree
        ..iface('enp3s0')
        ..defaultRoute('enp3s0');
      expect(await status(), const NetworkWired());
    });

    test('no default route is offline, on the medium that is up', () async {
      tree
        ..iface('eth0')
        ..iface('wlan0', wireless: true, operstate: 'down')
        ..noRoute();
      expect(await status(), const NetworkOffline(medium: NetworkMedium.wired));
    });

    test('a Wi-Fi box without route is offline on Wi-Fi', () async {
      tree
        ..iface('eth0', operstate: 'down')
        ..iface('wlan0', wireless: true, operstate: 'down')
        ..noRoute();
      expect(
        await status(),
        const NetworkOffline(medium: NetworkMedium.wireless),
      );
    });

    test('a route left on a downed interface is offline', () async {
      tree
        ..iface('eth0', operstate: 'down')
        ..defaultRoute('eth0');
      expect(await status(), const NetworkOffline(medium: NetworkMedium.wired));
    });

    test('a VPN takes the medium of the physical link under it', () async {
      tree
        ..iface('tun0', physical: false, operstate: 'unknown')
        ..iface('eth0', operstate: 'down')
        ..iface('wlan0', wireless: true)
        ..defaultRoute('tun0', metric: 50);
      expect(await status(), const NetworkWireless());
    });

    test('a bridge over a cable is wired, the cable winning', () async {
      tree
        ..iface('br0', physical: false)
        ..iface('eth0')
        ..iface('wlan0', wireless: true)
        ..defaultRoute('br0');
      expect(await status(), const NetworkWired());
    });

    test('an IPv6-only default route counts', () async {
      tree
        ..iface('eth0')
        ..noRoute()
        ..file(
          '/proc/net/ipv6_route',
          '${'0' * 32} 00 ${'0' * 32} 00 ${'0' * 32} ffffffff 00000001 00000000 00200200       lo\n'
              '${'0' * 32} 00 ${'0' * 32} 00 fe800000000000000000000000000001 00000400 00000001 00000000 00450003     eth0\n',
        );
      expect(await status(), const NetworkWired());
    });

    test('an unreadable tree is unknown, never an error', () async {
      expect(await status(), const NetworkUnknown());
    });

    test('a cable unplugged shows on the next kernel event', () async {
      tree
        ..iface('eth0')
        ..defaultRoute('eth0');
      final changes = StreamController<void>();
      addTearDown(changes.close);
      final seen = StreamController<NetworkStatus>();
      addTearDown(seen.close);
      final subscription = LinuxNetwork(
        root: tree.root,
        changes: () => changes.stream,
      ).watch().listen(seen.add);
      final statuses = StreamIterator(seen.stream);
      addTearDown(statuses.cancel);

      expect(await statuses.moveNext(), isTrue);
      expect(statuses.current, const NetworkWired());
      tree
        ..iface('eth0', operstate: 'down')
        ..noRoute();
      changes.add(null);
      expect(await statuses.moveNext(), isTrue);
      expect(
        statuses.current,
        const NetworkOffline(medium: NetworkMedium.wired),
      );

      await subscription.cancel();
      expect(changes.hasListener, isFalse);
    });
  });

  group('LinuxControllerBattery', () {
    late _Tree tree;
    setUp(() => tree = _Tree());
    tearDown(() => tree.delete());

    void supply(
      String name, {
      String? scope = 'Device',
      String? capacity,
      String? level,
      String status = 'Discharging',
      String? model,
      String? keys,
    }) {
      final dir = '/sys/class/power_supply/$name';
      tree.file('$dir/type', 'Battery');
      if (scope != null) tree.file('$dir/scope', scope);
      if (capacity != null) tree.file('$dir/capacity', capacity);
      if (level != null) tree.file('$dir/capacity_level', level);
      tree.file('$dir/status', status);
      if (model != null) tree.file('$dir/model_name', model);
      if (keys != null) {
        tree
          ..file('$dir/device/input/input7/capabilities/key', keys)
          ..file('$dir/device/input/input7/name', 'HID $name');
      }
    }

    Future<List<ControllerBattery>> batteries() =>
        LinuxControllerBattery(root: tree.root).batteries();

    test('keeps gamepads, leaves out keyboards and the laptop', () async {
      supply('BAT0', scope: null, capacity: '64');
      supply(
        'xpadneo-battery',
        capacity: '80',
        model: 'Xbox Wireless Controller',
        keys: _gamepadKeys,
      );
      supply('hid-keyboard', capacity: '40', keys: _keyboardKeys);
      expect(await batteries(), const [
        ControllerBattery(name: 'Xbox Wireless Controller', percent: 80),
      ]);
    });

    test(
      'reads the level, the charge and falls back on the input name',
      () async {
        supply(
          'ps-controller-battery',
          level: 'Low',
          status: 'Charging',
          keys: _gamepadKeys,
        );
        final [battery] = await batteries();
        expect(battery.name, 'HID ps-controller-battery');
        expect(battery.percent, isNull);
        expect(battery.level, BatteryLevel.low);
        expect(battery.charging, isTrue);
      },
    );

    test('names the event node the driver exports', () async {
      supply(
        'hid-xx-battery',
        capacity: '55',
        model: 'Xbox Wireless Controller',
        keys: _gamepadKeys,
      );
      tree
        ..dir(
          '/sys/class/power_supply/hid-xx-battery/device/input/input7/event',
        )
        ..dir(
          '/sys/class/power_supply/hid-xx-battery/device/input/input7/event/event20',
        );
      final [battery] = await batteries();
      expect(battery.inputNode, 'event20');
      expect(battery.percent, 55);
    });

    test('a device battery without input node is kept', () async {
      supply('gip0.0', capacity: '5');
      final [battery] = await batteries();
      expect(battery.name, 'gip0.0');
      expect(battery.level, BatteryLevel.critical);
      expect(battery.isLow, isTrue);
    });

    test('flags virtual uhid power supplies as isVirtual', () async {
      final fakeUhid = Directory(
        '${tree.root}/virtual/misc/uhid/0005:054C:0CE6.0001',
      )..createSync(recursive: true);
      const dir = '/sys/class/power_supply/ps-controller-battery-virtual';
      tree
        ..file('$dir/type', 'Battery')
        ..file('$dir/scope', 'Device')
        ..file('$dir/capacity', '100')
        ..file('$dir/status', 'Discharging')
        ..file(
          '$dir/model_name',
          'Sony Interactive Entertainment DualSense Wireless Controller',
        );
      Link('${tree.root}$dir/device').createSync(fakeUhid.path);

      final [battery] = await batteries();
      expect(battery.isVirtual, isTrue);
    });

    test('no power_supply directory: no battery', () async {
      expect(await batteries(), isEmpty);
    });

    test('a controller connected shows on the next uevent', () async {
      final changes = StreamController<void>();
      addTearDown(changes.close);
      final seen = StreamController<List<ControllerBattery>>();
      addTearDown(seen.close);
      final subscription = LinuxControllerBattery(
        root: tree.root,
        changes: () => changes.stream,
      ).watch().listen(seen.add);
      final readings = StreamIterator(seen.stream);
      addTearDown(readings.cancel);

      expect(await readings.moveNext(), isTrue);
      expect(readings.current, isEmpty);
      supply('gip0.0', capacity: '42');
      changes.add(null);
      expect(await readings.moveNext(), isTrue);
      expect(readings.current, const [
        ControllerBattery(name: 'gip0.0', percent: 42),
      ]);

      await subscription.cancel();
    });
  });

  group('Settings', () {
    test('status bar keys round-trip and default sensibly', () {
      expect(const Settings().statusBar.clockFormat, ClockFormat.h24);
      expect(const Settings().statusBar.showDate, isFalse);
      expect(const Settings().statusBar.showControllerBattery, isTrue);
      final settings = Settings.fromMap(const {
        'clock_format': '12h',
        'show_date': true,
        'show_controller_battery': false,
      });
      expect(settings.statusBar.clockFormat, ClockFormat.h12);
      expect(Settings.fromMap(settings.toMap()), settings);
      expect(settings.toMap()['clock_format'], '12h');
    });

    test('the interface size defaults to 100 % and stays within bounds', () {
      expect(const Settings().uiScale, 1);
      expect(Settings.fromMap(const {'ui_scale': 1.25}).uiScale, 1.25);
      expect(Settings.fromMap(const {'ui_scale': 4}).uiScale, 1.5);
      expect(Settings.fromMap(const {'ui_scale': .1}).uiScale, .75);
      expect(
        Settings.fromMap(const Settings(uiScale: 1.1).toMap()).uiScale,
        1.1,
      );
    });

    test('the clock row offers 24 h, 12 h, hidden', () {
      const strings = AppStrings('en');
      final editor = [
        for (final category in kSettingsSchema)
          for (final row in category.rows) ...[row, ...row.subRows],
      ].firstWhere((r) => r.label == 'Clock in the status bar').editor!;
      const settings = Settings();
      expect(editor.labels(settings, strings), ['24 h', '12 h', 'Hidden']);
      expect(editor.write(settings, 2).statusBar.showClock, isFalse);
      expect(editor.position(editor.write(settings, 1)), 1);
    });
  });

  group('StatusBar', () {
    Future<void> pump(
      WidgetTester tester, {
      Settings settings = const Settings(),
      NetworkStatus network = const NetworkUnknown(),
      List<ControllerBattery> batteries = const [],
      BatteryStatus? battery,
      String language = 'en',
    }) => tester.pumpWidget(
      MaterialApp(
        home: LauncherScope(
          theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
          strings: AppStrings(language),
          assetsRoot: '',
          child: LauncherStyleScope(
            unit: ResponsiveMetrics.of(const Size(1920, 1080)).scale,
            child: Scaffold(
              body: StatusBar(
                prefs: StatusBarPrefs.fromSettings(settings),
                metrics: ResponsiveMetrics.of(const Size(1920, 1080)),
                network: network,
                batteries: batteries,
                battery: battery,
                now: () => DateTime(2026, 10, 22, 15, 7),
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('the player is their avatar alone, without a name', (
      tester,
    ) async {
      await pump(
        tester,
        settings: const Settings(user: UserSettings(name: 'Camille')),
      );
      expect(find.byType(UserAvatar), findsOneWidget);
      expect(find.text('Camille'), findsNothing);
    });

    testWidgets('own battery: charging, low, absent, hidden', (tester) async {
      await pump(
        tester,
        battery: const BatteryStatus(
          percent: 80,
          charge: BatteryCharge.charging,
        ),
      );
      expect(find.text('80 %'), findsOneWidget);
      expect(find.byIcon(LucideIcons.zap), findsOneWidget);

      await pump(tester, battery: const BatteryStatus(percent: 9));
      // The glyph stays white, the figure alone turns red.
      final colors = LauncherTheme(accent: const Color(0xFF38BDF8)).colors;
      expect(tester.widget<Text>(find.text('9 %')).style?.color, colors.danger);
      expect(
        tester.widget<Icon>(find.byIcon(LucideIcons.battery)).color,
        colors.onSurface,
      );
      expect(find.byIcon(LucideIcons.zap), findsNothing);

      await pump(tester);
      expect(find.textContaining('%'), findsNothing);

      await pump(
        tester,
        settings: const Settings(
          statusBar: StatusBarSettings(showBattery: false),
        ),
        battery: const BatteryStatus(percent: 50),
      );
      expect(find.text('50 %'), findsNothing);
    });

    testWidgets('the network icon follows the medium', (tester) async {
      await pump(tester, network: const NetworkWired());
      expect(find.byIcon(LucideIcons.ethernetPort), findsOneWidget);

      await pump(tester, network: const NetworkWireless(signal: .1));
      expect(find.byIcon(LucideIcons.wifiLow), findsOneWidget);

      await pump(tester, network: const NetworkWireless(signal: .9));
      expect(find.byIcon(LucideIcons.wifi), findsOneWidget);

      // Nothing for a dead link.
      for (final medium in NetworkMedium.values) {
        await pump(tester, network: NetworkOffline(medium: medium));
        expect(
          find.descendant(
            of: find.byType(StatusBar),
            matching: find.byType(Icon),
          ),
          findsNothing,
        );
      }

      await pump(tester);
      expect(find.byIcon(LucideIcons.wifi), findsNothing);
      expect(find.byIcon(LucideIcons.ethernetPort), findsNothing);
    });

    testWidgets('the clock shows the date and the 12-hour format', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('15:07'), findsOneWidget);

      await pump(
        tester,
        settings: const Settings(
          statusBar: StatusBarSettings(
            clockFormat: ClockFormat.h12,
            showDate: true,
          ),
        ),
        language: 'fr',
      );
      expect(find.text('3:07 PM'), findsOneWidget);
      expect(find.text('jeu. 22 oct.'), findsOneWidget);
      // Both end on the right edge, the date under the clock.
      final bar = tester.getRect(find.byType(StatusBar));
      final date = tester.getRect(find.text('jeu. 22 oct.'));
      final clock = tester.getRect(find.text('3:07 PM'));
      expect(date.right, closeTo(bar.right, .01));
      expect(clock.right, closeTo(bar.right, .01));
      expect(date.top, greaterThanOrEqualTo(clock.bottom - .01));
      expect(date.bottom, lessThanOrEqualTo(bar.bottom));

      // It does not depend on the clock.
      await pump(
        tester,
        settings: const Settings(
          statusBar: StatusBarSettings(showClock: false, showDate: true),
        ),
        language: 'fr',
      );
      expect(find.text('jeu. 22 oct.'), findsOneWidget);
      expect(find.text('15:07'), findsNothing);
    });

    testWidgets('controller batteries can be hidden', (tester) async {
      const battery = ControllerBattery(name: 'Pad', percent: 50);
      await pump(tester, batteries: const [battery, battery]);
      // One gamepad, then every charge: "50/50 %".
      expect(find.byIcon(LucideIcons.gamepad2), findsOneWidget);
      expect(find.text('50'), findsNWidgets(2));

      await pump(
        tester,
        settings: const Settings(
          statusBar: StatusBarSettings(showControllerBattery: false),
        ),
        batteries: const [battery],
      );
      expect(find.byIcon(LucideIcons.gamepad2), findsNothing);
    });

    testWidgets('the items take no room when every slot is empty', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
            strings: const AppStrings('en'),
            assetsRoot: '',
            child: LauncherStyleScope(
              unit: ResponsiveMetrics.of(const Size(1920, 1080)).scale,
              child: Scaffold(
                body: StatusBar(
                  prefs: StatusBarPrefs.fromSettings(
                    const Settings(
                      statusBar: StatusBarSettings(showClock: false),
                    ),
                  ),
                  metrics: ResponsiveMetrics.of(const Size(1920, 1080)),
                  tunnelSlot: const SizedBox.shrink(),
                  networkSlot: const SizedBox.shrink(),
                  bluetoothSlot: const SizedBox.shrink(),
                  controllerBatteriesSlot: const SizedBox.shrink(),
                  batterySlot: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(FittedBox)), Size.zero);
    });

    testWidgets('the glyphs follow the interface size', (tester) async {
      Future<double> wifiAt(double scale) async {
        await tester.pumpWidget(
          MaterialApp(
            home: LauncherScope(
              theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
              strings: const AppStrings('en'),
              assetsRoot: '',
              child: LauncherStyleScope(
                unit: scale,
                child: Scaffold(
                  body: StatusBar(
                    prefs: StatusBarPrefs.fromSettings(const Settings()),
                    metrics: ResponsiveMetrics.of(
                      const Size(1920, 1080),
                      uiScale: scale,
                    ),
                    network: const NetworkWireless(signal: .9),
                  ),
                ),
              ),
            ),
          ),
        );
        return tester.getSize(find.byIcon(LucideIcons.wifi)).width;
      }

      final normal = await wifiAt(1);
      expect(normal, 30);
      expect(await wifiAt(1.3), closeTo(normal * 1.3, 1e-6));
    });
  });
}
