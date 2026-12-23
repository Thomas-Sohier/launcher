import 'dart:io';

import 'package:launcher_linux_ffi/evdev.dart';
import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:test/test.dart';

void main() {
  test('device state makes held buttons and axes non-neutral', () {
    expect(
      const EvdevDeviceState(pressedKeys: {}, nonNeutralAxes: {}).isNeutral,
      isTrue,
    );
    expect(
      const EvdevDeviceState(pressedKeys: {304}, nonNeutralAxes: {}).isNeutral,
      isFalse,
    );
    expect(
      const EvdevDeviceState(pressedKeys: {}, nonNeutralAxes: {0}).isNeutral,
      isFalse,
    );
  });

  test('EVIOCGABS ioctl adds the axis code to the low nr byte', () {
    expect(EvdevDevice.absInfoIoctl(0x00), 0x80184540); // ABS_X
    expect(EvdevDevice.absInfoIoctl(0x01), 0x80184541); // ABS_Y
    expect(EvdevDevice.absInfoIoctl(0x04), 0x80184544); // ABS_RY
    expect(EvdevDevice.absInfoIoctl(0x10), 0x80184550); // ABS_HAT0X
    expect(EvdevDevice.absInfoIoctl(0x3f), 0x8018457f); // max valid
    expect(() => EvdevDevice.absInfoIoctl(-1), throwsRangeError);
    expect(() => EvdevDevice.absInfoIoctl(0x40), throwsRangeError);
  });

  test('native operations reject unsupported platforms at call time', () {
    expect(() => EvdevDevice.open('/unused'), throwsUnsupportedError);
    expect(PosixSignals.new, throwsUnsupportedError);
  }, skip: Platform.isLinux ? 'Unsupported-platform contract' : false);

  test('Linux bindings load and report a missing evdev node', () {
    expect(PosixSignals().pidAlive(pid), isTrue);
    expect(() => EvdevDevice.open('/dev/input/launcher-test-does-not-exist'),
        throwsA(isA<FileSystemException>()));
  }, skip: !Platform.isLinux ? 'Requires 64-bit Linux libc' : false);
}
