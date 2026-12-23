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
}
