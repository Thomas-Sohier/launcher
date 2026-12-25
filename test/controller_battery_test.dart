import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/battery/presentation/battery_indicators.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_store.dart';
import 'package:switch_launcher/src/features/controllers/application/legion_go_battery_parser.dart';
import 'package:switch_launcher/src/features/controllers/application/linux_controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

class _FixedBatteries implements ControllerBatteryPort {
  const _FixedBatteries(this.values);

  final List<ControllerBattery> values;

  @override
  Stream<List<ControllerBattery>> watch({bool periodic = true}) =>
      Stream.value(values);
}

void main() {
  group('controllerBatterySide', () {
    test('detects left and right side tokens', () {
      expect(controllerBatterySide('Legion Go Controller Left'), 'L');
      expect(controllerBatterySide('Legion Go Controller Right'), 'R');
      expect(controllerBatterySide('joycon-l'), 'L');
      expect(controllerBatterySide('joycon-r'), 'R');
      expect(controllerBatterySide('pad_L'), 'L');
      expect(controllerBatterySide('pad_R'), 'R');
    });

    test('returns null when ambiguous or absent', () {
      expect(controllerBatterySide('Xbox Wireless Controller'), isNull);
      expect(controllerBatterySide('DualSense Controller'), isNull);
      expect(controllerBatterySide('Left / Right Pair'), isNull);
    });
  });

  group(
    'unmatchedControllerBatteriesProvider & weakestControllerBatteryProvider',
    () {
      test(
        'exposes unmatched detachable L/R batteries and includes them in weakest',
        () async {
          final container = ProviderContainer(
            overrides: [
              connectedGamepadsProvider.overrideWithValue(const [
                InputDeviceInfo(
                  eventPath: '/dev/input/event20',
                  name: 'Legion Go',
                  isGamepad: true,
                ),
              ]),
              controllerBatteryPortProvider.overrideWithValue(
                const _FixedBatteries([
                  ControllerBattery(
                    name: 'Legion Go',
                    percent: 90,
                    inputNode: 'event20',
                  ),
                  ControllerBattery(
                    name: 'Legion Go Controller Left',
                    percent: 35,
                  ),
                  ControllerBattery(
                    name: 'Legion Go Controller Right',
                    percent: 60,
                  ),
                ]),
              ),
            ],
          );
          addTearDown(container.dispose);
          container.listen(controllerBatteriesProvider, (_, __) {});
          await pumpEventQueue();

          final attached = container.read(controllerBatteriesByDeviceProvider);
          expect(attached.keys, ['/dev/input/event20']);
          expect(attached['/dev/input/event20']?.percent, 90);

          final unmatched = container.read(
            unmatchedControllerBatteriesProvider,
          );
          expect(unmatched.map((b) => (b.name, b.percent)), [
            ('Legion Go Controller Left', 35),
            ('Legion Go Controller Right', 60),
          ]);

          final weakest = container.read(weakestControllerBatteryProvider);
          expect(weakest?.name, 'Legion Go Controller Left');
          expect(weakest?.percent, 35);
        },
      );
    },
  );

  group('legion_go_battery_parser', () {
    test('parses detached 61EB capture (97% / 98%, both on battery)', () {
      const report = [
        0x04, 0x3c, 0x74, 0x01, 0x00, 0x61, 0x01, 0x62, //
        0x01, 0x01, 0x01, 0x01, 0x03, 0x03,
      ];
      final batteries = parseLegionGoBatteryReport(report);
      expect(batteries, const [
        ControllerBattery(name: legionGoLeftControllerName, percent: 97),
        ControllerBattery(name: legionGoRightControllerName, percent: 98),
      ]);
      expect(controllerBatterySide(batteries[0].name), 'L');
      expect(controllerBatterySide(batteries[1].name), 'R');
    });

    test('parses left-docked 61ED capture (98% charging / 96% battery)', () {
      const report = [
        0x04, 0x3c, 0x74, 0x01, 0x00, 0x62, 0x04, 0x60, //
        0x01, 0x01, 0x01, 0x01, 0x02, 0x03,
      ];
      final batteries = parseLegionGoBatteryReport(report);
      expect(batteries, const [
        ControllerBattery(
          name: legionGoLeftControllerName,
          percent: 98,
          charging: true,
          docked: true,
        ),
        ControllerBattery(name: legionGoRightControllerName, percent: 96),
      ]);
    });

    test('ignores invalid reports and disconnected handles', () {
      expect(parseLegionGoBatteryReport(const [0x04, 0x00]), isEmpty);
      expect(
        parseLegionGoBatteryReport(const [
          0x05, 0x3c, 0x74, 0x01, 0x00, 0x61, 0x01, 0x62, //
          0x01, 0x01, 0x01, 0x01, 0x03, 0x03,
        ]),
        isEmpty,
      );
      expect(
        parseLegionGoBatteryReport(const [
          0x04, 0x3c, 0x74, 0x01, 0x00, 0x00, 0x00, 0x60, //
          0x01, 0x01, 0x01, 0x01, 0x00, 0x03,
        ]),
        const [
          ControllerBattery(name: legionGoRightControllerName, percent: 96),
        ],
      );
    });

    test('parses status file format written by the optional helper', () {
      final batteries = parseLegionGoBatteryFile('''
# comment
left_percent=98
left_status=4
right_percent=96
right_status=1
left_link=2
right_link=3
''');
      expect(batteries, const [
        ControllerBattery(
          name: legionGoLeftControllerName,
          percent: 98,
          charging: true,
          docked: true,
        ),
        ControllerBattery(name: legionGoRightControllerName, percent: 96),
      ]);
      expect(parseLegionGoBatteryFile('bad=data\n'), isEmpty);
    });

    test(
      'visibleControllerBatteries hides docked charging and emulated gamepad',
      () {
        const leftDocked = ControllerBattery(
          name: legionGoLeftControllerName,
          percent: 100,
          charging: true,
          docked: true,
        );
        const rightDocked = ControllerBattery(
          name: legionGoRightControllerName,
          percent: 100,
          charging: true,
          docked: true,
        );
        const rightWireless = ControllerBattery(
          name: legionGoRightControllerName,
          percent: 72,
        );
        const emulatedDs5 = ControllerBattery(
          name: 'Sony Interactive Entertainment DualSense Wireless Controller',
          percent: 100,
        );
        const realOther = ControllerBattery(
          name: 'Xbox Wireless Controller',
          percent: 55,
        );

        expect(
          visibleControllerBatteries(
            const [leftDocked, rightDocked, emulatedDs5],
            inputPlumberPresent: true,
            targetGamepad: GamepadTarget.ds5,
          ),
          isEmpty,
        );

        expect(
          visibleControllerBatteries(
            const [leftDocked, rightWireless, emulatedDs5, realOther],
            inputPlumberPresent: true,
            targetGamepad: GamepadTarget.ds5,
          ),
          const [rightWireless, realOther],
        );

        // Without InputPlumber, a real DualSense remains visible.
        expect(
          visibleControllerBatteries(
            const [leftDocked, emulatedDs5],
            inputPlumberPresent: false,
            targetGamepad: GamepadTarget.ds5,
          ),
          const [emulatedDs5],
        );

        // Batteries flagged isVirtual are always hidden, even when a real
        // Bluetooth DualSense with the same name is also present.
        const virtualDs5 = ControllerBattery(
          name: 'Sony Interactive Entertainment DualSense Wireless Controller',
          percent: 100,
          isVirtual: true,
        );
        const realBtDs5 = ControllerBattery(
          name: 'Sony Interactive Entertainment DualSense Wireless Controller',
          percent: 64,
        );
        expect(
          visibleControllerBatteries(
            const [virtualDs5, rightWireless, realBtDs5],
            inputPlumberPresent: true,
            targetGamepad: GamepadTarget.xb360,
          ),
          const [rightWireless, realBtDs5],
        );
      },
    );

    test(
      'visibleControllerBatteriesProvider prefers global controller profile over settings',
      () async {
        const rightWireless = ControllerBattery(
          name: legionGoRightControllerName,
          percent: 72,
        );
        const emulatedDs5 = ControllerBattery(
          name: 'Sony Interactive Entertainment DualSense Wireless Controller',
          percent: 100,
        );
        final container = ProviderContainer(
          overrides: [
            controllerBatteryPortProvider.overrideWithValue(
              const _FixedBatteries([rightWireless, emulatedDs5]),
            ),
            inputPlumberPresentProvider.overrideWithValue(true),
            configProvider.overrideWith(
              () => _StaticConfig(
                LauncherConfig(settings: const Settings(), sections: const []),
              ),
            ),
            controllerProfileStoreProvider.overrideWithValue(
              MemoryControllerProfileStore(
                ControllerProfiles(
                  global: ControllerProfile(targetGamepad: GamepadTarget.ds5),
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(configProvider.future);
        await container.read(controllerProfilesProvider.notifier).loaded();
        final sub = container.listen(
          visibleControllerBatteriesProvider,
          (_, _) {},
        );
        addTearDown(sub.close);
        await pumpEventQueue();

        expect(container.read(visibleControllerBatteriesProvider), const [
          rightWireless,
        ]);
      },
    );
  });

  group('LinuxControllerBattery Legion Go sources', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('legion_batt_'));
    tearDown(() => temp.deleteSync(recursive: true));

    void writeFile(String path, String content) {
      (File(
        '${temp.path}$path',
      )..createSync(recursive: true)).writeAsStringSync(content);
    }

    test('reads fresh helper status file and ignores stale one', () async {
      writeFile(
        legionGoBatteryStatusFile,
        'left_percent=98\nleft_status=4\nright_percent=96\nright_status=1\n',
      );
      final fresh = LinuxControllerBattery(
        root: temp.path,
        changes: Stream.empty,
        clock: () => DateTime.now().add(const Duration(seconds: 10)),
      );
      expect(await fresh.batteries(), const [
        ControllerBattery(
          name: legionGoLeftControllerName,
          percent: 98,
          charging: true,
          docked: true,
        ),
        ControllerBattery(name: legionGoRightControllerName, percent: 96),
      ]);

      final stale = LinuxControllerBattery(
        root: temp.path,
        changes: Stream.empty,
        clock: () => DateTime.now().add(const Duration(minutes: 10)),
      );
      expect(await stale.batteries(), isEmpty);
    });

    test('falls back to readable hid-lenovo-go input2 hidraw node', () async {
      writeFile(
        '/sys/class/hidraw/hidraw1/device/uevent',
        'DRIVER=hid-lenovo-go\nHID_ID=0003:000017EF:000061ED\n'
            'HID_PHYS=usb-0000:c2:00.3-3/input1\n',
      );
      writeFile(
        '/sys/class/hidraw/hidraw2/device/uevent',
        'DRIVER=hid-lenovo-go\nHID_ID=0003:000017EF:000061ED\n'
            'HID_PHYS=usb-0000:c2:00.3-3/input2\n',
      );
      final report = List<int>.filled(64, 0)
        ..setRange(0, 14, const [
          0x04, 0x3c, 0x74, 0x01, 0x00, 0x62, 0x04, 0x60, //
          0x01, 0x01, 0x01, 0x01, 0x02, 0x03,
        ]);
      (File(
        '${temp.path}/dev/hidraw2',
      )..createSync(recursive: true)).writeAsBytesSync(report);

      final reader = LinuxControllerBattery(
        root: temp.path,
        changes: Stream.empty,
      );
      expect(await reader.batteries(), const [
        ControllerBattery(
          name: legionGoLeftControllerName,
          percent: 98,
          charging: true,
          docked: true,
        ),
        ControllerBattery(name: legionGoRightControllerName, percent: 96),
      ]);
    });
  });
}

class _StaticConfig extends ConfigNotifier {
  _StaticConfig(this.config);

  final LauncherConfig config;

  @override
  Future<LauncherConfig> build() async => config;
}
