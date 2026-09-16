import 'dart:io';

import 'package:launcher_linux_ffi/evdev.dart';
import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:test/test.dart';

void main() {
  test('empty polling avoids loading libc and has a bounded lifecycle', () {
    final poller = EvdevPoller();
    expect(poller.wait([], timeout: Duration.zero), isEmpty);
    expect(() => poller.wait([], timeout: const Duration(milliseconds: -1)),
        throwsArgumentError);
    poller.dispose();
    poller.dispose();
    expect(() => poller.wait([], timeout: Duration.zero), throwsStateError);
  });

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
