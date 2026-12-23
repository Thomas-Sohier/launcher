// Layer 2 — Sway/i3 IPC client (§3, §6.4).
//
// The launcher drives Sway over its Unix-socket IPC to move launched apps to a
// dedicated workspace, fullscreen them, switch focus back to workspace 1 on
// pause, and — crucially — to *observe the window tree* so it can associate a
// spawned PID with its Sway container (con_id). Static `for_window` rules in
// the Sway config are only safety nets (Annexe A.5).

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/sway/sway_protocol.dart';

/// Événement de fenêtre brut de Sway (change + conteneur JSON).
@immutable
class SwayWindowEvent {
  const SwayWindowEvent(this.change, Map<String, dynamic> container)
    : _container = container;

  final String change;
  final Map<String, dynamic> _container;
  Map<String, dynamic> get container => Map.unmodifiable(_container);

  int? get conId => container['id'] as int?;
  int? get pid => container['pid'] as int?;
  String? get appId => container['app_id'] as String?;
  String? get windowClass {
    final wp = container['window_properties'];
    return wp is Map ? wp['class'] as String? : null;
  }
}

/// Façade possédant les deux sockets nécessaires à une session Sway.
/// Consommée uniquement par `SwayCompositor`.
abstract interface class SwayIpc {
  Stream<SwayWindowEvent> get onWindow;
  Future<Map<String, dynamic>> getTree();
  Future<bool> runCommand(String command);
  Future<void> close();
}

class SocketSwayIpc implements SwayIpc {
  SocketSwayIpc({
    required SwayCommandClient commands,
    required SwayEventClient events,
  }) : _commands = commands,
       _events = events;

  final SwayCommandClient _commands;
  final SwayEventClient _events;

  @override
  Stream<SwayWindowEvent> get onWindow => _events.onWindow;

  @override
  Future<Map<String, dynamic>> getTree() => _commands.getTree();

  @override
  Future<bool> runCommand(String command) => _commands.runCommand(command);

  @override
  Future<void> close() async {
    await _events.close();
    await _commands.close();
  }
}

Future<Socket> _connect(String path) => Socket.connect(
  InternetAddress(path, type: InternetAddressType.unix),
  0,
).timeout(const Duration(seconds: 5));

/// Client de commandes Sway : canal requête/réponse avec FIFO pour éliminer les race conditions.
class SwayCommandClient {
  SwayCommandClient._(this._socket) {
    final parser = SwayFrameParser();
    _subscription = _socket.listen(
      (chunk) {
        try {
          for (final frame in parser.add(chunk)) {
            _handleReply(frame);
          }
        } catch (error, stackTrace) {
          _failConnection(error, stackTrace);
        }
      },
      onError: _failConnection,
      onDone: () => _failConnection(
        const SocketException('Sway command socket closed'),
        StackTrace.current,
      ),
    );
  }

  final Socket _socket;
  late final StreamSubscription<List<int>> _subscription;
  static const _requestTimeout = Duration(seconds: 5);
  bool _closed = false;

  // File d'attente séquentielle pour garantir l'ordre des réponses
  final Queue<Completer<String>> _pendingRequests = Queue<Completer<String>>();

  static Future<SwayCommandClient> connect(String socketPath) async {
    return SwayCommandClient._(await _connect(socketPath));
  }

  void _handleReply(SwayFrame frame) {
    if (frame.isEvent) return; // Ignore les événements parasites
    if (_pendingRequests.isNotEmpty) {
      final completer = _pendingRequests.removeFirst();
      if (!completer.isCompleted) {
        completer.complete(frame.payload);
      }
    }
  }

  void _failConnection(Object error, StackTrace stackTrace) {
    if (_closed) return;
    _closed = true;
    Log.sway.warning('command connection lost', error, stackTrace);
    _abortQueue(error);
    // Do not leave a dead Unix socket or listener behind after a late
    // parser/read error.
    unawaited(_subscription.cancel());
    unawaited(_socket.close());
  }

  void _abortQueue(Object error) {
    while (_pendingRequests.isNotEmpty) {
      final completer = _pendingRequests.removeFirst();
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }

  Future<String> _request(int type, [String payload = '']) async {
    if (_closed) throw const SocketException('Sway command socket closed');
    final completer = Completer<String>();
    _pendingRequests.addLast(completer);
    try {
      _socket.add(encodeSwayFrame(type, payload));
      return await completer.future.timeout(_requestTimeout);
    } on TimeoutException {
      // A timed-out reply cannot safely be removed from a FIFO: its late
      // response could satisfy the next request. Abort the whole connection.
      Log.sway.severe('IPC request type $type timed out: connection aborted');
      await close();
      throw TimeoutException(
        'Sway IPC request timed out after ${_requestTimeout.inSeconds}s',
      );
    } catch (_) {
      // A late socket/parser error invalidates the FIFO as well. Closing the
      // connection is safer than allowing a later response to be mispaired.
      if (!_closed) await close();
      rethrow;
    }
  }

  /// Exécute une ou plusieurs commandes Sway groupées (ex: `workspace 2; [con_id=42] focus`).
  Future<bool> runCommand(String command) async {
    final reply = await _request(SwayMsgType.runCommand, command);
    try {
      final results = jsonDecode(reply);
      if (results is List && results.isNotEmpty) {
        final ok = results.every((r) => r is Map && r['success'] == true);
        if (ok) {
          Log.sway.fine('command ok: $command');
        } else {
          Log.sway.warning('command failed: $command -> $reply');
        }
        return ok;
      }
      throw const FormatException('Sway command reply is not a non-empty list');
    } catch (_) {
      await close();
      rethrow;
    }
  }

  /// Récupère l'arbre complet des fenêtres sous forme de Map JSON.
  Future<Map<String, dynamic>> getTree() async {
    final reply = await _request(SwayMsgType.getTree);
    try {
      final tree = jsonDecode(reply);
      if (tree is! Map<String, dynamic>) {
        throw const FormatException('Sway tree reply is not an object');
      }
      return tree;
    } catch (_) {
      await close();
      rethrow;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _abortQueue(const SocketException('SwayCommandClient closed'));
    await _subscription.cancel();
    await _socket.close();
  }
}

/// Client d'écoute des événements Sway (sur sa propre socket dédiée).
class SwayEventClient {
  SwayEventClient._(this._socket) : _subscriptionAck = Completer<bool>();

  final Socket _socket;
  final Completer<bool> _subscriptionAck;
  bool _closed = false;
  final _windows = StreamController<SwayWindowEvent>.broadcast();
  late final StreamSubscription<List<int>> _subscription;
  Future<void>? _closing;

  Stream<SwayWindowEvent> get onWindow => _windows.stream;

  static Future<SwayEventClient> subscribe(
    String socketPath,
    List<String> events,
  ) async {
    final client = SwayEventClient._(await _connect(socketPath));
    Log.sway.info('event socket connected, subscribing to $events');
    final parser = SwayFrameParser();

    client._subscription = client._socket.listen(
      (chunk) {
        try {
          for (final frame in parser.add(chunk)) {
            client._dispatch(frame);
          }
        } catch (error, stackTrace) {
          client._notifySocketError(error, stackTrace);
        }
      },
      onDone: () => client._notifySocketError(
        const SocketException('Sway event socket closed'),
        StackTrace.current,
      ),
      onError: client._notifySocketError,
    );

    client._socket.add(
      encodeSwayFrame(SwayMsgType.subscribe, jsonEncode(events)),
    );
    try {
      final ok = await client._subscriptionAck.future.timeout(
        const Duration(seconds: 5),
      );
      if (!ok) {
        throw const SocketException('Sway event subscription was rejected');
      }
    } catch (_) {
      await client.close();
      rethrow;
    }
    return client;
  }

  void _notifySocketError(Object error, StackTrace stackTrace) {
    if (_closed) return;
    _closed = true;
    Log.sway.warning('event socket error', error, stackTrace);
    if (!_subscriptionAck.isCompleted) {
      _subscriptionAck.completeError(error, stackTrace);
    }
    _closing = _disposeResources();
    unawaited(_closing);
  }

  Future<void> _disposeResources() async {
    await _subscription.cancel();
    await _socket.close();
    await _windows.close();
  }

  void _dispatch(SwayFrame f) {
    if (_closed) return;
    if (!f.isEvent) {
      if (!_subscriptionAck.isCompleted) {
        try {
          // Un objet ici, là où `RUN_COMMAND` rend une liste.
          final reply = jsonDecode(f.payload);
          final ok = reply is Map && reply['success'] == true;
          _subscriptionAck.complete(ok);
        } catch (e) {
          _subscriptionAck.completeError(e);
        }
      }
      return;
    }
    if (f.eventType == swayWindowEventType) {
      try {
        final decoded = jsonDecode(f.payload);
        if (decoded is! Map) {
          throw const FormatException('window event is not an object');
        }
        final change = decoded['change'] as String? ?? '';
        final container = decoded['container'];
        if (container is Map<String, dynamic>) {
          _windows.add(SwayWindowEvent(change, container));
        } else if (container is Map) {
          _windows.add(
            SwayWindowEvent(change, container.cast<String, dynamic>()),
          );
        }
      } catch (error, stackTrace) {
        _notifySocketError(error, stackTrace);
      }
    }
  }

  Future<void> close() {
    if (_closed) return _closing ?? Future<void>.value();
    _closed = true;
    if (!_subscriptionAck.isCompleted) {
      _subscriptionAck.completeError(
        const SocketException('Sway event socket closed'),
      );
    }
    return _closing = _disposeResources();
  }
}
