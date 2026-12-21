// Layer 2 — Sway/i3 IPC client (§3, §6.4).
//
// The launcher drives Sway over its Unix-socket IPC to move launched apps to a
// dedicated workspace, fullscreen them, switch focus back to workspace 1 on
// pause, and — crucially — to *observe the window tree* so it can associate a
// spawned PID with its Sway container (con_id). Static `for_window` rules in
// the Sway config are only safety nets (Annexe A.5).
//
// Wire format (i3 IPC): the 6-byte magic "i3-ipc", a uint32 payload length and
// a uint32 message type (both host-endian → little-endian on x86-64/aarch64),
// then a JSON payload. Event replies have the high bit (0x80000000) set on the type.

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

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

/// Types de messages et requêtes IPC Sway/i3.
class SwayMsgType {
  static const int runCommand = 0;
  static const int getWorkspaces = 1;
  static const int subscribe = 2;
  static const int getOutputs = 3;
  static const int getTree = 4;

  const SwayMsgType._();
}

const int _eventBit = 0x80000000;
const int _windowEventType = 3;

final Uint8List _magic = Uint8List.fromList(utf8.encode('i3-ipc'));

/// Résout le chemin de la socket IPC Sway selon la spécification Linux XDG.
String? resolveSwaySocketPath() {
  final env = Platform.environment;

  // 1. Variable d'environnement directe (priorité absolue)
  final sock = env['SWAYSOCK'] ?? env['I3SOCK'];
  if (sock != null && sock.isNotEmpty && File(sock).existsSync()) {
    return sock;
  }

  // 2. Exploration via XDG_RUNTIME_DIR (standard freedesktop / systemd)
  final xdgRuntime = env['XDG_RUNTIME_DIR'];
  if (xdgRuntime != null && xdgRuntime.isNotEmpty) {
    final candidate = _findSwaySocketInDir(xdgRuntime);
    if (candidate != null) return candidate;
  }

  // 3. Repli : Scan automatique de tous les répertoires d'utilisateurs /run/user/*
  final runUserDir = Directory('/run/user');
  if (runUserDir.existsSync()) {
    try {
      for (final userDir in runUserDir.listSync()) {
        if (userDir is Directory) {
          final candidate = _findSwaySocketInDir(userDir.path);
          if (candidate != null) return candidate;
        }
      }
    } catch (_) {}
  }

  return null;
}

String? _findSwaySocketInDir(String dirPath) {
  final dir = Directory(dirPath);
  if (!dir.existsSync()) return null;
  try {
    for (final f in dir.listSync()) {
      final base = f.path.split('/').last;
      if (base.startsWith('sway-ipc.') && base.endsWith('.sock')) {
        return f.path;
      }
    }
  } catch (_) {}
  return null;
}

/// Trame IPC i3/Sway décodée.
class _Frame {
  const _Frame(this.type, this.payload);
  final int type;
  final String payload;
  bool get isEvent => (type & _eventBit) != 0;
  int get eventType => type & ~_eventBit;
}

/// Parseur incrémental haute performance pour le flux binaire i3-ipc.
class _FrameParser {
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  Iterable<_Frame> add(List<int> chunk) sync* {
    _buffer.add(chunk);
    final data = _buffer.toBytes();
    var offset = 0;

    while (data.length - offset >= 14) {
      // Validation du magic "i3-ipc" (6 octets)
      var magicValid = true;
      for (var i = 0; i < 6; i++) {
        if (data[offset + i] != _magic[i]) {
          magicValid = false;
          break;
        }
      }

      if (!magicValid) {
        _buffer.clear();
        throw const FormatException('Sway IPC: bad stream magic sequence');
      }

      final view = ByteData.sublistView(data, offset);
      final length = view.getUint32(6, Endian.little);
      final type = view.getUint32(10, Endian.little);
      final frameTotal = 14 + length;

      // Attendre les octets restants si la trame est incomplète
      if (data.length - offset < frameTotal) break;

      final payloadBytes = Uint8List.sublistView(
        data,
        offset + 14,
        offset + frameTotal,
      );
      final payload = utf8.decode(payloadBytes);

      yield _Frame(type, payload);
      offset += frameTotal;
    }

    _buffer.clear();
    if (offset < data.length) {
      _buffer.add(Uint8List.sublistView(data, offset));
    }
  }
}

Uint8List _encode(int type, String payload) {
  final body = utf8.encode(payload);
  final out = BytesBuilder(copy: false);
  out.add(_magic);

  final header = ByteData(8)
    ..setUint32(0, body.length, Endian.little)
    ..setUint32(4, type, Endian.little);

  out.add(header.buffer.asUint8List());
  out.add(body);
  return out.toBytes();
}

/// Client de commandes Sway : canal requête/réponse avec FIFO pour éliminer les race conditions.
class SwayCommandClient {
  SwayCommandClient._(this._socket) {
    final parser = _FrameParser();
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
      onError: (Object err, StackTrace stackTrace) =>
          _failConnection(err, stackTrace),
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

  static Future<SwayCommandClient> connect([String? socketPath]) async {
    final path = socketPath ?? resolveSwaySocketPath();
    if (path == null) {
      throw StateError(
        'SWAYSOCK not set and no sway-ipc socket found on system',
      );
    }
    final socket = await Socket.connect(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    ).timeout(const Duration(seconds: 5));
    return SwayCommandClient._(socket);
  }

  void _handleReply(_Frame frame) {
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
      _socket.add(_encode(type, payload));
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

/// Façade possédant les deux sockets nécessaires à une session Sway.
/// Consommée uniquement par `SwayCompositor`.
abstract interface class SwayIpc {
  Stream<SwayWindowEvent> get onWindow;
  Future<Map<String, dynamic>> getTree();
  Future<bool> runCommand(String command);
  Future<void> close();
}

class IpcSwayPort implements SwayIpc {
  IpcSwayPort({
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

/// Client d'écoute des événements Sway (sur sa propre socket dédiée).
class SwayEventClient {
  SwayEventClient._(this._socket) : _subscriptionAck = Completer<bool>();

  final Socket _socket;
  final Completer<bool> _subscriptionAck;
  bool _closed = false;
  final _windows = StreamController<SwayWindowEvent>.broadcast();
  final _shutdown = StreamController<void>.broadcast();
  late final StreamSubscription<List<int>> _subscription;

  Stream<SwayWindowEvent> get onWindow => _windows.stream;
  Stream<void> get onShutdown => _shutdown.stream;

  static Future<SwayEventClient> subscribe(
    List<String> events, [
    String? socketPath,
  ]) async {
    final path = socketPath ?? resolveSwaySocketPath();
    if (path == null) {
      throw StateError(
        'SWAYSOCK not set and no sway-ipc socket found on system',
      );
    }
    final socket = await Socket.connect(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    ).timeout(const Duration(seconds: 5));
    Log.sway.info('event socket connected, subscribing to $events');
    final client = SwayEventClient._(socket);
    final parser = _FrameParser();

    client._subscription = socket.listen(
      (chunk) {
        try {
          for (final frame in parser.add(chunk)) {
            client._dispatch(frame);
          }
        } catch (error, stackTrace) {
          client._notifySocketError(error, stackTrace);
        }
      },
      onDone: () {
        client._notifySocketError(
          const SocketException('Sway event socket closed'),
          StackTrace.current,
        );
        if (!client._shutdown.isClosed) client._shutdown.add(null);
      },
      onError: (Object error, StackTrace stackTrace) =>
          client._notifySocketError(error, stackTrace),
    );

    socket.add(_encode(SwayMsgType.subscribe, jsonEncode(events)));
    try {
      final ok = await client._subscriptionAck.future.timeout(
        const Duration(seconds: 5),
      );
      if (!ok) throw StateError('Sway event subscription was rejected');
    } catch (_) {
      await client.close();
      rethrow;
    }
    return client;
  }

  void _notifySocketError(Object error, StackTrace stackTrace) {
    Log.sway.warning('event socket error', error, stackTrace);
    if (!_subscriptionAck.isCompleted) {
      _subscriptionAck.completeError(error, stackTrace);
    }
    if (!_shutdown.isClosed) _shutdown.addError(error, stackTrace);
  }

  void _dispatch(_Frame f) {
    if (!f.isEvent) {
      if (!_subscriptionAck.isCompleted) {
        try {
          final value = jsonDecode(f.payload);
          final ok =
              value is List &&
              value.isNotEmpty &&
              value.every((item) => item is Map && item['success'] == true);
          _subscriptionAck.complete(ok);
        } catch (e) {
          _subscriptionAck.completeError(e);
        }
      }
      return;
    }
    if (f.eventType == _windowEventType) {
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

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (!_subscriptionAck.isCompleted) {
      _subscriptionAck.completeError(
        const SocketException('Sway event socket closed'),
      );
    }
    await _subscription.cancel();
    await _socket.close();
    await _windows.close();
    await _shutdown.close();
  }
}

/// Utilitaires de recherche rapide dans l'arbre Sway (zéro allocation intermédiaire).
class SwayTree {
  const SwayTree._();

  /// Parcours en profondeur pour associer un conteneur Sway aux PIDs de l'application.
  static Map<String, dynamic>? findByPids(
    Map<String, dynamic> tree,
    Set<int> pids,
  ) {
    final stack = <Map<dynamic, dynamic>>[tree];

    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final pid = node['pid'];
      if (pid is int && pids.contains(pid)) {
        return node is Map<String, dynamic>
            ? node
            : node.cast<String, dynamic>();
      }

      for (final key in const ['nodes', 'floating_nodes']) {
        final children = node[key];
        if (children is List) {
          for (var i = 0; i < children.length; i++) {
            final child = children[i];
            if (child is Map) stack.add(child);
          }
        }
      }
    }
    return null;
  }

  /// Collecte l'ensemble des `con_id` actifs dans l'arbre.
  static Set<int> allConIds(Map<String, dynamic> tree) {
    final ids = <int>{};
    final stack = <Map<dynamic, dynamic>>[tree];

    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final id = node['id'];
      if (id is int && node['pid'] != null) ids.add(id);

      for (final key in const ['nodes', 'floating_nodes']) {
        final children = node[key];
        if (children is List) {
          for (var i = 0; i < children.length; i++) {
            final child = children[i];
            if (child is Map) stack.add(child);
          }
        }
      }
    }
    return ids;
  }
}
