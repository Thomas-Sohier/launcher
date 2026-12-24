import 'dart:async';

import 'package:launcher_daemon_client/src/framing.dart';
import 'package:launcher_daemon_client/src/protocol.dart';
import 'package:launcher_daemon_client/src/transport.dart';
import 'package:logging/logging.dart';

/// Multiplexing IPC client for `switch-launcherd`. A lost connection is not
/// retried: the owner replaces the client.
class DaemonClient {
  DaemonClient({
    required DaemonTransportConnector connector,
    this.requestTimeout = const Duration(seconds: 5),
    int maxPayloadBytes = kDaemonMaxPayloadBytes,
  }) : assert(requestTimeout > Duration.zero, 'requestTimeout must be > 0'),
       _connector = connector,
       _encoder = FrameEncoder(maxPayloadBytes: maxPayloadBytes),
       _decoder = FrameDecoder(maxPayloadBytes: maxPayloadBytes);

  static final Logger _log = Logger('launcher_daemon_client');

  final DaemonTransportConnector _connector;
  final Duration requestTimeout;

  final FrameEncoder _encoder;
  final FrameDecoder _decoder;

  final Map<int, _PendingRequest> _pending = <int, _PendingRequest>{};

  DaemonTransport? _transport;
  // ignore: cancel_subscriptions, cancelled in dispose() and _handleDisconnect().
  StreamSubscription<List<int>>? _incomingSub;
  Future<void>? _connecting;

  bool _disposed = false;
  int _nextId = 1;

  /// Whether a live transport is currently attached.
  bool get isConnected => _transport != null;

  /// Establishes a connection to the daemon. Concurrent callers share the same
  /// attempt.
  Future<void> connect() {
    if (_disposed) {
      return Future<void>.error(
        const DaemonException(
          DaemonErrorDto(
            code: DaemonErrorCodes.disposed,
            message: 'DaemonClient has been disposed',
          ),
        ),
      );
    }
    if (isConnected) return Future<void>.value();
    return _connecting ??= _performConnect().whenComplete(
      () => _connecting = null,
    );
  }

  /// Sends [command] and awaits its correlated response payload.
  ///
  /// Throws [DaemonException] if disconnected, disposed, timed out, or if the
  /// daemon responds with `ok: false`.
  Future<Map<String, Object?>> send(
    DaemonCommand command, {
    Duration? timeout,
  }) {
    final transport = _transport;
    if (_disposed) {
      return Future<Map<String, Object?>>.error(
        DaemonException(
          const DaemonErrorDto(
            code: DaemonErrorCodes.disposed,
            message: 'DaemonClient has been disposed',
          ),
          cmd: command.cmd,
        ),
      );
    }
    if (transport == null) {
      return Future<Map<String, Object?>>.error(
        DaemonException(
          const DaemonErrorDto(
            code: DaemonErrorCodes.disconnected,
            message: 'Not connected to daemon',
          ),
          cmd: command.cmd,
        ),
      );
    }

    final id = _nextId++;
    final effectiveTimeout = timeout ?? requestTimeout;
    final frame = _encoder.encodeJson(command.toJson(id: id));

    final completer = Completer<Map<String, Object?>>();
    final timer = Timer(effectiveTimeout, () {
      final pending = _pending.remove(id);
      if (pending == null || pending.completer.isCompleted) return;
      pending.completer.completeError(
        DaemonException(
          DaemonErrorDto(
            code: DaemonErrorCodes.timeout,
            message:
                'Request "${command.cmd}" timed out after '
                '${effectiveTimeout.inMilliseconds} ms',
          ),
          cmd: command.cmd,
          requestId: id,
        ),
      );
    });

    _pending[id] = _PendingRequest(
      cmd: command.cmd,
      completer: completer,
      timer: timer,
    );

    try {
      transport.send(frame);
    } on Object catch (error) {
      _pending.remove(id);
      timer.cancel();
      completer.completeError(
        DaemonException(
          DaemonErrorDto(
            code: DaemonErrorCodes.ioError,
            message: 'Failed to send "${command.cmd}": $error',
          ),
          cmd: command.cmd,
          requestId: id,
        ),
      );
    }

    return completer.future;
  }

  /// Sends the v1 `hello` handshake command.
  Future<Map<String, Object?>> sendHello({
    int protocolVersion = kDaemonProtocolVersion,
    String? clientName,
    String? clientVersion,
    Duration? timeout,
  }) => send(
    DaemonCommand.hello(
      protocolVersion: protocolVersion,
      clientName: clientName,
      clientVersion: clientVersion,
    ),
    timeout: timeout,
  );

  /// Releases the transport and fails every pending request.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    _failAllPending(
      code: DaemonErrorCodes.disposed,
      message: 'DaemonClient disposed before receiving response',
    );

    final sub = _incomingSub;
    _incomingSub = null;
    await sub?.cancel();

    final transport = _transport;
    _transport = null;
    _decoder.reset();
    await transport?.close();
  }

  Future<void> _performConnect() async {
    final transport = await _connector();
    if (_disposed) {
      await transport.close();
      throw const DaemonException(
        DaemonErrorDto(
          code: DaemonErrorCodes.disposed,
          message: 'DaemonClient was disposed during connect',
        ),
      );
    }

    _decoder.reset();
    _transport = transport;
    _incomingSub = transport.incoming.listen(
      (chunk) => _handleChunk(transport, chunk),
      onError: (Object error) =>
          _handleDisconnect(transport, reason: 'Transport error: $error'),
      onDone: () => _handleDisconnect(transport, reason: 'Transport closed'),
    );
  }

  void _handleChunk(DaemonTransport source, List<int> chunk) {
    if (!identical(_transport, source)) return;

    final List<Map<String, Object?>> messages;
    try {
      messages = _decoder.add(chunk);
    } on DaemonFramingException catch (error) {
      _log.warning('Framing error from daemon: ${error.message}');
      _handleDisconnect(
        source,
        code: DaemonErrorCodes.framingError,
        reason: error.message,
      );
      return;
    }

    for (final message in messages) {
      // Binaries older than the OSD-only daemon also push events.
      if (message.containsKey('event')) continue;
      if (message.containsKey('id')) {
        _handleResponse(message);
      } else {
        _log.warning('Ignoring unrecognized daemon message: $message');
      }
    }
  }

  void _handleResponse(Map<String, Object?> message) {
    final DaemonResponse response;
    try {
      response = DaemonResponse.fromJson(message);
    } on FormatException catch (error) {
      _log.warning('Ignoring malformed daemon response: ${error.message}');
      return;
    }

    final pending = _pending.remove(response.id);
    if (pending == null) {
      _log.fine('Ignoring response for unknown request id=${response.id}');
      return;
    }
    pending.timer.cancel();
    if (pending.completer.isCompleted) return;

    if (response.ok) {
      pending.completer.complete(response.result);
    } else {
      pending.completer.completeError(
        DaemonException(
          response.error!,
          cmd: pending.cmd,
          requestId: response.id,
        ),
      );
    }
  }

  void _handleDisconnect(
    DaemonTransport source, {
    required String reason,
    String code = DaemonErrorCodes.disconnected,
  }) {
    if (!identical(_transport, source)) return;

    _transport = null;
    final sub = _incomingSub;
    _incomingSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    _decoder.reset();
    unawaited(source.close());

    _failAllPending(code: code, message: reason);
  }

  void _failAllPending({required String code, required String message}) {
    if (_pending.isEmpty) return;
    final entries = _pending.entries.toList(growable: false);
    _pending.clear();
    for (final entry in entries) {
      final pending = entry.value;
      pending.timer.cancel();
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(
          DaemonException(
            DaemonErrorDto(code: code, message: message),
            cmd: pending.cmd,
            requestId: entry.key,
          ),
        );
      }
    }
  }
}

class _PendingRequest {
  const _PendingRequest({
    required this.cmd,
    required this.completer,
    required this.timer,
  });

  final String cmd;
  final Completer<Map<String, Object?>> completer;
  final Timer timer;
}
