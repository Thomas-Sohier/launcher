import 'dart:async';
import 'dart:math' as math;

import 'package:launcher_daemon_client/src/framing.dart';
import 'package:launcher_daemon_client/src/protocol.dart';
import 'package:launcher_daemon_client/src/transport.dart';
import 'package:logging/logging.dart';

/// Connection lifecycle state exposed by [DaemonClient].
enum DaemonConnectionState { disconnected, connecting, connected, disposed }

/// Multiplexing, auto-reconnecting IPC client for `switch-launcherd`.
class DaemonClient {
  DaemonClient({
    required DaemonTransportConnector connector,
    this.requestTimeout = const Duration(seconds: 5),
    this.initialReconnectDelay = const Duration(milliseconds: 200),
    this.maxReconnectDelay = const Duration(seconds: 5),
    this.reconnectBackoffFactor = 2.0,
    int maxPayloadBytes = kDaemonMaxPayloadBytes,
    this.autoReconnect = true,
    this.onConnected,
  }) : assert(requestTimeout > Duration.zero, 'requestTimeout must be > 0'),
       assert(
         initialReconnectDelay >= Duration.zero,
         'initialReconnectDelay must be >= 0',
       ),
       assert(
         maxReconnectDelay >= initialReconnectDelay,
         'maxReconnectDelay must be >= initialReconnectDelay',
       ),
       assert(
         reconnectBackoffFactor >= 1.0,
         'reconnectBackoffFactor must be >= 1.0',
       ),
       _connector = connector,
       _encoder = FrameEncoder(maxPayloadBytes: maxPayloadBytes),
       _decoder = FrameDecoder(maxPayloadBytes: maxPayloadBytes);

  static final Logger _log = Logger('launcher_daemon_client');

  final DaemonTransportConnector _connector;
  final Duration requestTimeout;
  final Duration initialReconnectDelay;
  final Duration maxReconnectDelay;
  final double reconnectBackoffFactor;
  final bool autoReconnect;

  /// Optional callback invoked after every successful connection or reconnect
  /// (for example, to send `hello` and synchronize the snapshot).
  final Future<void> Function(DaemonClient client)? onConnected;

  final FrameEncoder _encoder;
  final FrameDecoder _decoder;

  final StreamController<DaemonEvent> _eventsController =
      StreamController<DaemonEvent>.broadcast();
  final StreamController<DaemonConnectionState> _stateController =
      StreamController<DaemonConnectionState>.broadcast();

  final Map<int, _PendingRequest> _pending = <int, _PendingRequest>{};

  DaemonTransport? _transport;
  // ignore: cancel_subscriptions, cancelled in dispose() and _handleDisconnect().
  StreamSubscription<List<int>>? _incomingSub;
  Timer? _reconnectTimer;
  Future<void>? _connectInFlight;

  DaemonConnectionState _state = DaemonConnectionState.disconnected;
  int _nextId = 1;
  int _reconnectAttempt = 0;

  /// Current connection state.
  DaemonConnectionState get connectionState => _state;

  /// Whether a live transport is currently attached.
  bool get isConnected => _state == DaemonConnectionState.connected;

  /// Broadcast stream of connection state transitions.
  Stream<DaemonConnectionState> get connectionStates => _stateController.stream;

  /// Broadcast stream of unsolicited daemon events.
  Stream<DaemonEvent> get events => _eventsController.stream;

  /// Establishes a connection to the daemon.
  ///
  /// Safe to call concurrently: simultaneous callers share the same in-flight
  /// attempt. On failure, schedules a retry with bounded exponential backoff if
  /// [autoReconnect] is enabled, then rethrows the connection error.
  Future<void> connect() {
    if (_state == DaemonConnectionState.disposed) {
      throw const DaemonException(
        DaemonErrorDto(
          code: DaemonErrorCodes.disposed,
          message: 'DaemonClient has been disposed',
        ),
      );
    }
    if (_state == DaemonConnectionState.connected) {
      return Future<void>.value();
    }
    final existing = _connectInFlight;
    if (existing != null) {
      return existing;
    }
    final future = _performConnect();
    _connectInFlight = future;
    void clearInFlight() {
      if (identical(_connectInFlight, future)) {
        _connectInFlight = null;
      }
    }

    unawaited(
      future.then<void>(
        (_) => clearInFlight(),
        onError: (Object _) => clearInFlight(),
      ),
    );
    return future;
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
    if (_state == DaemonConnectionState.disposed) {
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
    if (transport == null || _state != DaemonConnectionState.connected) {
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

  /// Releases all resources, cancels timers/subscriptions, and closes streams.
  Future<void> dispose() async {
    if (_state == DaemonConnectionState.disposed) return;
    _setState(DaemonConnectionState.disposed);
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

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

    await _eventsController.close();
    await _stateController.close();
  }

  Future<void> _performConnect() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _setState(DaemonConnectionState.connecting);

    final DaemonTransport transport;
    try {
      transport = await _connector();
    } on Object catch (error) {
      _log.fine('Daemon connection attempt failed: $error');
      if (_state != DaemonConnectionState.disposed) {
        _setState(DaemonConnectionState.disconnected);
        _scheduleReconnect();
      }
      rethrow;
    }

    if (_state == DaemonConnectionState.disposed) {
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
    _reconnectAttempt = 0;

    _incomingSub = transport.incoming.listen(
      (chunk) => _handleChunk(transport, chunk),
      onError: (Object error) =>
          _handleDisconnect(transport, reason: 'Transport error: $error'),
      onDone: () => _handleDisconnect(transport, reason: 'Transport closed'),
    );

    _setState(DaemonConnectionState.connected);

    final hook = onConnected;
    if (hook != null) {
      try {
        await hook(this);
      } on Object catch (error) {
        _log.warning('onConnected callback failed: $error');
      }
    }
  }

  void _handleChunk(DaemonTransport source, List<int> chunk) {
    if (!identical(_transport, source) ||
        _state == DaemonConnectionState.disposed) {
      return;
    }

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
      if (message.containsKey('event')) {
        _handleEvent(message);
      } else if (message.containsKey('id')) {
        _handleResponse(message);
      } else {
        _log.warning('Ignoring unrecognized daemon message: $message');
      }
    }
  }

  void _handleEvent(Map<String, Object?> message) {
    final DaemonEvent event;
    try {
      event = DaemonEvent.fromJson(message);
    } on FormatException catch (error) {
      _log.warning('Ignoring malformed daemon event: ${error.message}');
      return;
    }
    if (!_eventsController.isClosed) {
      _eventsController.add(event);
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

    if (_state != DaemonConnectionState.disposed) {
      _setState(DaemonConnectionState.disconnected);
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (!autoReconnect || _state == DaemonConnectionState.disposed) return;
    if (_reconnectTimer != null) return;

    final delay = _nextReconnectDelay();
    _reconnectAttempt++;
    _log.fine(
      'Scheduling daemon reconnect attempt $_reconnectAttempt in '
      '${delay.inMilliseconds} ms',
    );
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (_state == DaemonConnectionState.disposed ||
          _state == DaemonConnectionState.connected ||
          _connectInFlight != null) {
        return;
      }
      unawaited(
        connect().catchError((Object error) {
          _log.fine('Reconnect attempt failed: $error');
        }),
      );
    });
  }

  Duration _nextReconnectDelay() {
    final baseMicros = initialReconnectDelay.inMicroseconds;
    final maxMicros = maxReconnectDelay.inMicroseconds;
    if (baseMicros <= 0) return Duration.zero;
    final scaled =
        baseMicros * math.pow(reconnectBackoffFactor, _reconnectAttempt);
    final clamped = math.min(maxMicros.toDouble(), scaled).round();
    return Duration(microseconds: clamped);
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

  void _setState(DaemonConnectionState next) {
    if (_state == next) return;
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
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
