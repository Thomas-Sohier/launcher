// Guard against AF_UNIX sockets in tests on Windows.
//
// On Windows 11 24H2 (build 26100) the kernel driver afunix.sys calls a null
// pointer when flutter_tester opens Unix domain sockets: bugcheck 0xD1, the
// whole machine reboots (five times in December 2026). Sway IPC and D-Bus
// both live on Unix sockets, so a test that reaches a real one must never
// run there. This override refuses the connection in Dart, before any native
// call, and names the culprit instead of crashing the PC.

import 'dart:io';

/// Installs the guard for the whole test process when running on Windows.
void installUnixSocketGuard() {
  if (Platform.isWindows) IOOverrides.global = NoUnixSocketsOverrides();
}

final class NoUnixSocketsOverrides extends IOOverrides {
  static Never _refuse(Object? address) => throw UnsupportedError(
    'AF_UNIX socket refused in tests on Windows ($address): afunix.sys '
    'bugchecks the machine (0xD1). Inject a fake instead of a real socket, '
    'or skip the test on Windows before creating it.',
  );

  static bool _isUnix(Object? address) =>
      address is InternetAddress && address.type == InternetAddressType.unix;

  @override
  Future<Socket> socketConnect(
    Object? host,
    int port, {
    Object? sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) {
    if (_isUnix(host) || _isUnix(sourceAddress)) _refuse(host);
    return super.socketConnect(
      host,
      port,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
      timeout: timeout,
    );
  }

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    Object? host,
    int port, {
    Object? sourceAddress,
    int sourcePort = 0,
  }) {
    if (_isUnix(host) || _isUnix(sourceAddress)) _refuse(host);
    return super.socketStartConnect(
      host,
      port,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
    );
  }

  @override
  Future<ServerSocket> serverSocketBind(
    Object? address,
    int port, {
    int backlog = 0,
    bool v6Only = false,
    bool shared = false,
  }) {
    if (_isUnix(address)) _refuse(address);
    return super.serverSocketBind(
      address,
      port,
      backlog: backlog,
      v6Only: v6Only,
      shared: shared,
    );
  }
}
