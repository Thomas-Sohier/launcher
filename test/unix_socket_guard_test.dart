import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/no_unix_sockets.dart';

/// The guard installed by flutter_test_config.dart must stop AF_UNIX sockets
/// in Dart on Windows: reaching afunix.sys reboots the machine (see
/// test/support/no_unix_sockets.dart). These tests never call
/// `Socket.connect` themselves: they check that the guard is the installed
/// override, then call the override directly, so a missing guard fails the
/// test instead of crashing the PC.
void main() {
  final address = InternetAddress(
    '${Directory.systemTemp.path}/no-such-socket',
    type: InternetAddressType.unix,
  );
  final windowsOnly = Platform.isWindows ? false : 'Windows-only guard';

  test('the guard is the installed IO override on Windows', () {
    expect(IOOverrides.current, isA<NoUnixSocketsOverrides>());
  }, skip: windowsOnly);

  test('the guard refuses a Unix connect before any native call', () {
    final guard = NoUnixSocketsOverrides();
    expect(
      () => guard.socketConnect(address, 0),
      throwsA(isA<UnsupportedError>()),
    );
    expect(
      () => guard.socketStartConnect(address, 0),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('the guard refuses a Unix server bind before any native call', () {
    expect(
      () => NoUnixSocketsOverrides().serverSocketBind(address, 0),
      throwsA(isA<UnsupportedError>()),
    );
  });
}
