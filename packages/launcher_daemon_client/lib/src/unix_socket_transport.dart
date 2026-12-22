import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:launcher_daemon_client/src/protocol.dart';
import 'package:launcher_daemon_client/src/transport.dart';
import 'package:path/path.dart' as p;

/// Resolves the `switch-launcherd` Unix socket path from [environment].
///
/// Honors `SWITCH_LAUNCHER_DAEMON_SOCK` first, then falls back to
/// `$XDG_RUNTIME_DIR/switch-launcher/daemon.sock`. Returns `null` if neither
/// variable is set.
String? resolveDaemonSocketPath({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final override = env[kDaemonSocketEnvVar];
  if (override != null && override.isNotEmpty) {
    return override;
  }
  final runtimeDir = env['XDG_RUNTIME_DIR'];
  if (runtimeDir == null || runtimeDir.isEmpty) {
    return null;
  }
  return p.join(runtimeDir, kDefaultDaemonSocketDir, kDefaultDaemonSocketName);
}

/// `AF_UNIX` stream socket implementation of [DaemonTransport].
///
/// Never instantiate this in automated tests (on Windows 11 24H2, `afunix.sys`
/// can bugcheck on Unix domain sockets). Tests must inject a fake transport.
class UnixSocketDaemonTransport implements DaemonTransport {
  UnixSocketDaemonTransport._(this._socket)
    : _done = _socket.done.then((_) {}, onError: (_) {});

  /// Connects to the Unix domain socket at [socketPath].
  ///
  /// Throws [UnsupportedError] on Windows.
  static Future<UnixSocketDaemonTransport> connect(
    String socketPath, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    if (Platform.isWindows) {
      throw UnsupportedError(
        'AF_UNIX daemon sockets are not supported on Windows.',
      );
    }
    // ignore: close_sinks, owned and closed by UnixSocketDaemonTransport.close().
    final socket = await Socket.connect(
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
      timeout: timeout,
    );
    return UnixSocketDaemonTransport._(socket);
  }

  final Socket _socket;
  final Future<void> _done;
  bool _closed = false;

  @override
  Stream<Uint8List> get incoming => _socket;

  @override
  void send(Uint8List bytes) {
    if (_closed) return;
    _socket.add(bytes);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _socket.close();
    } on Object {
      // Closing a peer-reset socket can throw; ensure destroy still runs.
    } finally {
      _socket.destroy();
    }
  }

  @override
  Future<void> get done => _done;
}
