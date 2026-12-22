import 'dart:async';
import 'dart:typed_data';

/// Abstract byte-stream transport used by [DaemonClient].
///
/// Keeping the client decoupled from `dart:io` lets unit tests inject an
/// in-memory transport without ever opening a real `AF_UNIX` socket.
abstract interface class DaemonTransport {
  /// Raw bytes received from the daemon.
  Stream<Uint8List> get incoming;

  /// Enqueues raw bytes to be written to the daemon.
  void send(Uint8List bytes);

  /// Gracefully closes the transport. Must be safe to call more than once.
  Future<void> close();

  /// Completes when the underlying transport closes.
  Future<void> get done;
}

/// Factory invoked by [DaemonClient] on initial connect and reconnect attempts.
typedef DaemonTransportConnector = Future<DaemonTransport> Function();
