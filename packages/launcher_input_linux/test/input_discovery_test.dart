import 'dart:io';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_linux/src/input_discovery.dart';
import 'package:launcher_input_linux/src/input_isolate.dart';
import 'package:launcher_input_linux/src/stick_axis_decoder.dart';
import 'package:test/test.dart';

void main() {
  test('isExcluded matches regex patterns case-insensitively', () {
    final patterns = [
      RegExp(r'^Microsoft X-Box 360 pad$', caseSensitive: false),
      RegExp(r'^InputPlumber', caseSensitive: false),
      RegExp(r'Legion', caseSensitive: false),
    ];

    expect(
      InputDiscovery.isExcluded('Microsoft X-Box 360 pad', patterns),
      isTrue,
    );
    expect(
      InputDiscovery.isExcluded('inputplumber virtual mouse', patterns),
      isTrue,
    );
    expect(InputDiscovery.isExcluded('Lenovo Legion Go S', patterns), isTrue);
    expect(
      InputDiscovery.isExcluded('DualSense Wireless Controller', patterns),
      isFalse,
    );
    expect(InputDiscovery.isExcluded('8BitDo Pro 2', patterns), isFalse);
  });

  test('scan skips excluded devices in both by-id and direct event passes', () {
    final temp = Directory.systemTemp.createTempSync('discovery_test_');
    addTearDown(() => temp.deleteSync(recursive: true));

    final byId = Directory('${temp.path}/by-id')..createSync();
    final devInput = Directory('${temp.path}/dev')..createSync();
    final sysInput = Directory('${temp.path}/sys')..createSync();

    void addNode(String event, String name) {
      File('${devInput.path}/$event').createSync();
      Directory('${sysInput.path}/$event/device').createSync(recursive: true);
      File('${sysInput.path}/$event/device/name').writeAsStringSync('$name\n');
    }

    addNode('event1', 'Microsoft X-Box 360 pad');
    addNode('event2', 'InputPlumber Keyboard');
    addNode('event3', 'DualSense Wireless Controller');
    addNode('event4', 'Legion Go Controller');
    Link('${byId.path}/usb-gamepad-event-joystick')
        .createSync('${devInput.path}/event1');
    Link('${byId.path}/usb-dualsense-event-joystick')
        .createSync('${devInput.path}/event3');

    final excluded = [
      RegExp(r'^Microsoft X-Box 360 pad$', caseSensitive: false),
      RegExp(r'^InputPlumber', caseSensitive: false),
      RegExp(r'Legion', caseSensitive: false),
    ];

    final found = InputDiscovery.scan(
      excludedPatterns: excluded,
      byIdDirPath: byId.path,
      devInputDirPath: devInput.path,
      sysInputDirPath: sysInput.path,
    );

    expect(found.map((d) => d.name).toList(), [
      'DualSense Wireless Controller',
    ]);
    expect(found.single.isGamepad, isTrue);
  });

  test('touchscreens, touchpads, styluses and mice are never marked as gamepad',
      () {
    final temp = Directory.systemTemp.createTempSync('discovery_nonpad_');
    addTearDown(() => temp.deleteSync(recursive: true));

    final byId = Directory('${temp.path}/by-id')..createSync();
    final devInput = Directory('${temp.path}/dev')..createSync();
    final sysInput = Directory('${temp.path}/sys')..createSync();

    void addNode(String event, String name) {
      File('${devInput.path}/$event').createSync();
      Directory('${sysInput.path}/$event/device').createSync(recursive: true);
      File('${sysInput.path}/$event/device/name').writeAsStringSync('$name\n');
    }

    addNode('event1', 'Goodix Capacitive TouchScreen');
    addNode('event2', 'DualSense Wireless Controller Touchpad');
    addNode('event3', 'Wacom Stylus Controller');
    addNode('event4', 'Gaming Mouse Controller');
    addNode('event5', 'Xbox Wireless Controller');
    addNode('event6', 'DualSense Wireless Controller Motion Sensors');
    addNode('event7', 'DualSense Wireless Controller Headset Jack');

    final found = InputDiscovery.scan(
      byIdDirPath: byId.path,
      devInputDirPath: devInput.path,
      sysInputDirPath: sysInput.path,
    );

    final byName = {for (final d in found) d.name: d.isGamepad};
    expect(byName['Goodix Capacitive TouchScreen'], isFalse);
    expect(byName['DualSense Wireless Controller Touchpad'], isFalse);
    expect(byName['Wacom Stylus Controller'], isFalse);
    expect(byName['Gaming Mouse Controller'], isFalse);
    expect(byName['DualSense Wireless Controller Motion Sensors'], isFalse);
    expect(byName['DualSense Wireless Controller Headset Jack'], isFalse);
    expect(byName['Xbox Wireless Controller'], isTrue);
  });

  test('EV_ABS decoding is gated to gamepad paths only', () {
    const touchPath = '/dev/input/event1';
    const padPath = '/dev/input/event5';
    final gamepadPaths = {padPath};
    final decoder = StickAxisDecoder()..configureDevice(padPath);
    const event = InputEvent(3, NavAbsCode.absX, 30000);

    expect(shouldDecodeAbsForDevice(touchPath, gamepadPaths), isFalse);
    expect(shouldDecodeAbsForDevice(padPath, gamepadPaths), isTrue);

    final touchEvents = shouldDecodeAbsForDevice(touchPath, gamepadPaths)
        ? decoder.feed(touchPath, event)
        : const <NavEvent>[];
    final padEvents = shouldDecodeAbsForDevice(padPath, gamepadPaths)
        ? decoder.feed(padPath, event)
        : const <NavEvent>[];

    expect(touchEvents, isEmpty);
    expect(padEvents, hasLength(1));
  });

  test(
      'excludeVirtualDevices skips uinput/uhid/BUS_VIRTUAL but keeps real BT/USB',
      () {
    final temp = Directory.systemTemp.createTempSync('discovery_virtual_');
    addTearDown(() => temp.deleteSync(recursive: true));

    final byId = Directory('${temp.path}/by-id')..createSync();
    final devInput = Directory('${temp.path}/dev')..createSync();
    final sysInput = Directory('${temp.path}/sys')..createSync();

    // Fake sysfs target trees mimicking Linux kernel layouts.
    final fakeVirtualUinput = Directory('${temp.path}/virtual/input/input10')
      ..createSync(recursive: true);
    final fakeVirtualUhid =
        Directory('${temp.path}/virtual/misc/uhid/0005:054C:0CE6.0001')
          ..createSync(recursive: true);
    final fakeRealBtUhid =
        Directory('${temp.path}/virtual/misc/uhid/0005:054C:0CE6.0002')
          ..createSync(recursive: true);
    final fakeRealUsb =
        Directory('${temp.path}/pci0000:00/usb1/0003:054C:0CE6.0003')
          ..createSync(recursive: true);
    final fakeBusVirtual = Directory('${temp.path}/plain/bus_virtual')
      ..createSync(recursive: true);
    // InputPlumber virtual ds5 uhid: BUS_USB (0003), empty phys, synthetic MAC
    // in uniq. Must still be classified as virtualTarget.
    final fakeInputPlumberDs5 =
        Directory('${temp.path}/virtual/misc/uhid/0003:054C:0CE6.000C')
          ..createSync(recursive: true);

    void addNode(
      String event,
      String name, {
      required Directory target,
      required String bustype,
      String? phys,
      String? uniq,
    }) {
      File('${devInput.path}/$event').createSync();
      File('${target.path}/name').writeAsStringSync('$name\n');
      Directory('${target.path}/id').createSync(recursive: true);
      File('${target.path}/id/bustype').writeAsStringSync('$bustype\n');
      if (phys != null) {
        File('${target.path}/phys').writeAsStringSync('$phys\n');
      }
      if (uniq != null) {
        File('${target.path}/uniq').writeAsStringSync('$uniq\n');
      }
      Directory('${sysInput.path}/$event').createSync(recursive: true);
      Link('${sysInput.path}/$event/device').createSync(target.path);
    }

    addNode(
      'event1',
      'Microsoft X-Box 360 pad',
      target: fakeVirtualUinput,
      bustype: '0003',
    );
    addNode(
      'event2',
      'Sony Interactive Entertainment DualSense Wireless Controller',
      target: fakeVirtualUhid,
      bustype: '0005',
    );
    addNode(
      'event3',
      'DualSense Wireless Controller',
      target: fakeRealBtUhid,
      bustype: '0005',
      phys: '1c:91:80:aa:bb:cc',
      uniq: '90:b6:85:11:22:33',
    );
    addNode(
      'event4',
      'DualSense Wireless Controller USB',
      target: fakeRealUsb,
      bustype: '0003',
    );
    addNode(
      'event5',
      'Virtual Bus Controller',
      target: fakeBusVirtual,
      bustype: '0006',
    );
    addNode(
      'event6',
      'Sony Interactive Entertainment DualSense Wireless Controller',
      target: fakeInputPlumberDs5,
      bustype: '0003',
      phys: '',
      uniq: '9d:4c:d6:d5:05:02',
    );

    final all = InputDiscovery.scan(
      byIdDirPath: byId.path,
      devInputDirPath: devInput.path,
      sysInputDirPath: sysInput.path,
    );
    final origins = {
      for (final d in all) d.eventPath.split('/').last: d.origin
    };
    expect(origins['event1'], InputDeviceOrigin.virtualTarget);
    expect(origins['event2'], InputDeviceOrigin.virtualTarget);
    expect(origins['event3'], InputDeviceOrigin.external);
    expect(origins['event4'], InputDeviceOrigin.external);
    expect(origins['event5'], InputDeviceOrigin.virtualTarget);
    expect(origins['event6'], InputDeviceOrigin.virtualTarget);

    final filtered = InputDiscovery.scan(
      excludeVirtualDevices: true,
      byIdDirPath: byId.path,
      devInputDirPath: devInput.path,
      sysInputDirPath: sysInput.path,
    );
    expect(filtered.map((d) => d.eventPath.split('/').last).toList(), [
      'event3',
      'event4',
    ]);
  });
}
