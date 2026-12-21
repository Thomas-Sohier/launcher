import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The guard installed by flutter_test_config.dart must stop AF_UNIX sockets
/// in Dart on Windows: reaching afunix.sys reboots the machine (see
/// test/support/no_unix_sockets.dart). The address points nowhere, and the
/// override throws before any native call.
void main() {
  final address = InternetAddress(
    '${Directory.systemTemp.path}/no-such-socket',
    type: InternetAddressType.unix,
  );

  test('a Unix socket connect is refused on Windows', () {
    expect(() => Socket.connect(address, 0), throwsA(isA<UnsupportedError>()));
  }, skip: Platform.isWindows ? false : 'Windows-only guard');

  test('a Unix server bind is refused on Windows', () {
    expect(
      () => ServerSocket.bind(address, 0),
      throwsA(isA<UnsupportedError>()),
    );
  }, skip: Platform.isWindows ? false : 'Windows-only guard');
}
