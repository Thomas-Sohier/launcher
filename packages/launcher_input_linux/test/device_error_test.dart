import 'dart:io';
import 'dart:isolate';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_linux/src/device_error.dart';
import 'package:test/test.dart';

void main() {
  InputDeviceFailure reasonOf(int errno) => deviceError(
        '/dev/input/event0',
        FileSystemException(
          'Cannot open evdev node',
          '/dev/input/event0',
          OSError('', errno),
        ),
      ).reason;

  test('refused access: EPERM, EACCES', () {
    for (final errno in [1, 13]) {
      expect(reasonOf(errno), InputDeviceFailure.permissionDenied);
    }
  });

  test('gone before opening: ENOENT, ENXIO, ENODEV', () {
    for (final errno in [2, 6, 19]) {
      expect(reasonOf(errno), InputDeviceFailure.vanished);
    }
  });

  test('errno which only starts like those is another failure', () {
    for (final errno in [22, 24, 60, 130]) {
      expect(reasonOf(errno), InputDeviceFailure.other);
    }
  });

  test('the error crosses an isolate boundary', () async {
    final inbox = ReceivePort();
    await Isolate.spawn(_sendRefusal, inbox.sendPort);
    expect(
      await inbox.first,
      const InputDeviceUnavailable('p', InputDeviceFailure.permissionDenied),
    );
  });

  test('a failure without errno is another failure', () {
    final error = deviceError('/dev/input/event0', StateError('closed'));
    expect(error.reason, InputDeviceFailure.other);
    expect(error.message, contains('/dev/input/event0'));
  });
}

void _sendRefusal(SendPort out) => out.send(
      const InputDeviceUnavailable('p', InputDeviceFailure.permissionDenied),
    );
