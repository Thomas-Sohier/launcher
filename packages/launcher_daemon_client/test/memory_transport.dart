import 'dart:async';
import 'dart:typed_data';

import 'package:launcher_daemon_client/launcher_daemon_client.dart';

/// In-memory [DaemonTransport] used by unit tests (zero `AF_UNIX` sockets).
class MemoryDaemonTransport implements DaemonTransport {
  MemoryDaemonTransport() : _doneCompleter = Completer<void>();

  final StreamController<Uint8List> _incoming =
      StreamController<Uint8List>.broadcast();
  final List<Uint8List> sentFrames = <Uint8List>[];
  final FrameDecoder _sentDecoder = FrameDecoder();
  final List<Map<String, Object?>> sentMessages = <Map<String, Object?>>[];
  final Completer<void> _doneCompleter;
  final StreamController<Map<String, Object?>> _sentController =
      StreamController<Map<String, Object?>>.broadcast();

  bool closed = false;

  /// Stream of JSON messages sent by the client over this transport.
  Stream<Map<String, Object?>> get onSentMessage => _sentController.stream;

  @override
  Stream<Uint8List> get incoming => _incoming.stream;

  @override
  void send(Uint8List bytes) {
    if (closed) {
      throw StateError('MemoryDaemonTransport is closed');
    }
    sentFrames.add(Uint8List.fromList(bytes));
    for (final message in _sentDecoder.add(bytes)) {
      sentMessages.add(message);
      if (!_sentController.isClosed) {
        _sentController.add(message);
      }
    }
  }

  /// Injects raw bytes as if they arrived from the daemon.
  void receiveBytes(List<int> bytes) {
    if (closed || _incoming.isClosed) return;
    _incoming.add(Uint8List.fromList(bytes));
  }

  /// Encodes and injects a JSON message as if it arrived from the daemon.
  void receiveJson(Map<String, Object?> message) {
    receiveBytes(const FrameEncoder().encodeJson(message));
  }

  /// Simulates an error coming from the peer transport.
  void receiveError(Object error) {
    if (closed || _incoming.isClosed) return;
    _incoming.addError(error);
  }

  /// Simulates the daemon closing its side of the connection.
  Future<void> closeFromServer() => close();

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _incoming.close();
    await _sentController.close();
    if (!_doneCompleter.isCompleted) {
      _doneCompleter.complete();
    }
  }

  @override
  Future<void> get done => _doneCompleter.future;
}
