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
  }) : assert(requestTimeout > Duration.zero, 'requestTimeout must be > 0'),
       _connector = connector;

  static final Logger _log = Logger('launcher_daemon_client');

  final DaemonTransportConnector _connector;
  final Duration requestTimeout;

  final FrameEncoder _encoder = const FrameEncoder();

  _Link _link = const _Disconnected();
  int _nextId = 1;

  /// Whether a live transport is currently attached.
  bool get isConnected => _link is _Connected;

  /// Establishes a connection to the daemon. Concurrent callers share the same
  /// attempt.
  Future<void> connect() {
    switch (_link) {
      case _Disposed():
        return Future<void>.error(
          const DaemonException(
            DaemonErrorDto(
              code: DaemonErrorCodes.disposed,
              message: 'DaemonClient has been disposed',
            ),
          ),
        );
      case _Connected():
        return Future<void>.value();
      case _Connecting(:final attempt):
        return attempt;
      case _Disconnected():
        final attempt = _open().whenComplete(() {
          // Still connecting once the attempt is over: it failed.
          if (_link is _Connecting) _link = const _Disconnected();
        });
        _link = _Connecting(attempt);
        return attempt;
    }
  }

  /// Sends [command] and awaits its correlated response payload.
  ///
  /// Throws [DaemonException] if disconnected, disposed, timed out, or if the
  /// daemon responds with `ok: false`.
  Future<Map<String, Object?>> send(DaemonCommand command) {
    Future<Map<String, Object?>> refuse(String code, String message) =>
        Future<Map<String, Object?>>.error(
          DaemonException(
            DaemonErrorDto(code: code, message: message),
            cmd: command.cmd,
          ),
        );
    return switch (_link) {
      final _Connected link => _request(link, command),
      _Disposed() => refuse(
        DaemonErrorCodes.disposed,
        'DaemonClient has been disposed',
      ),
      _Disconnected() || _Connecting() => refuse(
        DaemonErrorCodes.disconnected,
        'Not connected to daemon',
      ),
    };
  }

  Future<Map<String, Object?>> _request(
    _Connected link,
    DaemonCommand command,
  ) {
    final id = _nextId++;
    final frame = _encoder.encodeJson(command.toJson(id: id));

    final completer = Completer<Map<String, Object?>>();
    final timer = Timer(requestTimeout, () {
      final pending = link.pending.remove(id);
      if (pending == null) return;
      pending.completer.completeError(
        DaemonException(
          DaemonErrorDto(
            code: DaemonErrorCodes.timeout,
            message:
                'Request "${command.cmd}" timed out after '
                '${requestTimeout.inMilliseconds} ms',
          ),
          cmd: command.cmd,
          requestId: id,
        ),
      );
    });

    link.pending[id] = _PendingRequest(
      cmd: command.cmd,
      completer: completer,
      timer: timer,
    );

    try {
      link.transport.send(frame);
    } on Object catch (error) {
      link.pending.remove(id);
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
  Future<Map<String, Object?>> sendHello({String? clientName}) =>
      send(DaemonCommand.hello(clientName: clientName));

  /// Releases the transport and fails every pending request.
  Future<void> dispose() async {
    final link = _link;
    _link = const _Disposed();
    switch (link) {
      case _Connected():
        _failPending(
          link,
          code: DaemonErrorCodes.disposed,
          message: 'DaemonClient disposed before receiving response',
        );
        await link.incoming.cancel();
        await link.transport.close();
      // A pending attempt closes its own transport in [_open].
      case _Disconnected() || _Connecting() || _Disposed():
        break;
    }
  }

  Future<void> _open() async {
    final transport = await _connector();
    if (_link is _Disposed) {
      await transport.close();
      throw const DaemonException(
        DaemonErrorDto(
          code: DaemonErrorCodes.disposed,
          message: 'DaemonClient was disposed during connect',
        ),
      );
    }

    late final _Connected link;
    link = _Connected(
      transport,
      transport.incoming.listen(
        (chunk) => _handleChunk(link, chunk),
        onError: (Object error) =>
            _handleDisconnect(link, reason: 'Transport error: $error'),
        onDone: () => _handleDisconnect(link, reason: 'Transport closed'),
      ),
    );
    _link = link;
  }

  void _handleChunk(_Connected link, List<int> chunk) {
    if (!identical(_link, link)) return;

    final List<Map<String, Object?>> messages;
    try {
      messages = link.decoder.add(chunk);
    } on DaemonFramingException catch (error) {
      _log.warning('Framing error from daemon: ${error.message}');
      _handleDisconnect(
        link,
        code: DaemonErrorCodes.framingError,
        reason: error.message,
      );
      return;
    }

    for (final message in messages) {
      // Binaries older than the OSD-only daemon also push events.
      if (message.containsKey('event')) continue;
      if (message.containsKey('id')) {
        _handleResponse(link, message);
      } else {
        _log.warning('Ignoring unrecognized daemon message: $message');
      }
    }
  }

  void _handleResponse(_Connected link, Map<String, Object?> message) {
    final DaemonResponse response;
    try {
      response = DaemonResponse.fromJson(message);
    } on FormatException catch (error) {
      _log.warning('Ignoring malformed daemon response: ${error.message}');
      return;
    }

    final pending = link.pending.remove(response.id);
    if (pending == null) {
      _log.fine('Ignoring response for unknown request id=${response.id}');
      return;
    }
    pending.timer.cancel();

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
    _Connected link, {
    required String reason,
    String code = DaemonErrorCodes.disconnected,
  }) {
    if (!identical(_link, link)) return;

    _link = const _Disconnected();
    unawaited(link.incoming.cancel());
    unawaited(link.transport.close());

    _failPending(link, code: code, message: reason);
  }

  void _failPending(
    _Connected link, {
    required String code,
    required String message,
  }) {
    final entries = link.pending.entries.toList(growable: false);
    link.pending.clear();
    for (final entry in entries) {
      final pending = entry.value;
      pending.timer.cancel();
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

/// The life of a [DaemonClient]: what only exists with a live transport is
/// held by [_Connected].
sealed class _Link {
  const _Link();
}

class _Disconnected extends _Link {
  const _Disconnected();
}

class _Connecting extends _Link {
  const _Connecting(this.attempt);

  final Future<void> attempt;
}

class _Connected extends _Link {
  _Connected(this.transport, this.incoming);

  final DaemonTransport transport;
  final StreamSubscription<List<int>> incoming;

  /// A partial frame must not outlive its connection.
  final FrameDecoder decoder = FrameDecoder();
  final Map<int, _PendingRequest> pending = <int, _PendingRequest>{};
}

class _Disposed extends _Link {
  const _Disposed();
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
