// Layer 2 — Sway/i3 IPC client (§3, §6.4).
//
// The launcher drives Sway over its Unix-socket IPC to move launched apps to a
// dedicated workspace, fullscreen them, switch focus back to workspace 1 on
// pause, and — crucially — to *observe the window tree* so it can associate a
// spawned PID with its Sway container (con_id). Static `for_window` rules in
// the Sway config are only safety nets (Annexe A.5).
//
// Wire format (i3 IPC): the 6-byte magic "i3-ipc", a uint32 payload length and
// a uint32 message type (both host-endian → little-endian on x86-64), then a
// JSON payload. Event replies have the high bit (0x80000000) set on the type.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// IPC message / reply types we use.
class SwayMsgType {
  static const int runCommand = 0;
  static const int getWorkspaces = 1;
  static const int subscribe = 2;
  static const int getOutputs = 3;
  static const int getTree = 4;

  const SwayMsgType._();
}

const int _eventBit = 0x80000000;
// Event type (low bits) for the "window" event.
const int _windowEventType = 3;

final Uint8List _magic = Uint8List.fromList(utf8.encode('i3-ipc'));

/// Resolves the Sway IPC socket path: prefer $SWAYSOCK (set inside the
/// session), else fall back to the $I3SOCK / documented run path.
String? resolveSwaySocketPath() {
  final env = Platform.environment;
  final sock = env['SWAYSOCK'] ?? env['I3SOCK'];
  if (sock != null && sock.isNotEmpty) return sock;
  // Best-effort scan of the XDG runtime dir (mirrors Annexe A.4).
  final uid = env['UID'];
  final run = uid != null ? '/run/user/$uid' : null;
  if (run != null && Directory(run).existsSync()) {
    for (final f in Directory(run).listSync()) {
      final base = f.path.split('/').last;
      if (base.startsWith('sway-ipc.') && base.endsWith('.sock')) {
        return f.path;
      }
    }
  }
  return null;
}

/// One decoded IPC frame (either a reply or an event).
class _Frame {
  _Frame(this.type, this.payload);
  final int type;
  final String payload;
  bool get isEvent => (type & _eventBit) != 0;
  int get eventType => type & ~_eventBit;
}

/// Incremental parser that turns a byte stream into [_Frame]s.
class _FrameParser {
  final BytesBuilder _buf = BytesBuilder(copy: false);

  Iterable<_Frame> add(List<int> chunk) sync* {
    _buf.add(chunk);
    final data = _buf.takeBytes();
    var offset = 0;

    while (true) {
      if (data.length - offset < 14) break; // 6 magic + 4 len + 4 type
      // Validate magic.
      var magicOk = true;
      for (var i = 0; i < 6; i++) {
        if (data[offset + i] != _magic[i]) {
          magicOk = false;
          break;
        }
      }
      if (!magicOk) {
        throw const FormatException('Sway IPC: bad magic in stream');
      }
      final view = ByteData.sublistView(data, offset);
      final len = view.getUint32(6, Endian.little);
      final type = view.getUint32(10, Endian.little);
      final total = 14 + len;
      if (data.length - offset < total) break; // wait for more bytes
      final payload =
          utf8.decode(Uint8List.sublistView(data, offset + 14, offset + total));
      yield _Frame(type, payload);
      offset += total;
    }

    if (offset < data.length) {
      _buf.add(Uint8List.sublistView(data, offset));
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

/// A launcher-relevant window event.
class SwayWindowEvent {
  SwayWindowEvent(this.change, this.container);

  /// e.g. "new", "close", "focus", "title", "fullscreen_mode".
  final String change;

  /// The `container` object from the event (a Sway tree node).
  final Map<String, dynamic> container;

  int? get conId => container['id'] as int?;
  int? get pid => container['pid'] as int?;
  String? get appId => container['app_id'] as String?;
  String? get windowClass {
    final wp = container['window_properties'];
    return wp is Map ? wp['class'] as String? : null;
  }
}

/// Command connection to Sway: request/response over its own socket.
class SwayCommandClient {
  SwayCommandClient._(this._socket, this._frames);

  final Socket _socket;
  final Stream<_Frame> _frames;

  static Future<SwayCommandClient> connect([String? socketPath]) async {
    final path = socketPath ?? resolveSwaySocketPath();
    if (path == null) {
      throw StateError('SWAYSOCK not set and no sway-ipc socket found');
    }
    final socket = await Socket.connect(
        InternetAddress(path, type: InternetAddressType.unix), 0);
    final parser = _FrameParser();
    final frames = socket
        .expand((chunk) => parser.add(chunk))
        .asBroadcastStream();
    return SwayCommandClient._(socket, frames);
  }

  Future<String> _request(int type, [String payload = '']) async {
    final done = Completer<String>();
    late StreamSubscription<_Frame> sub;
    sub = _frames.listen((f) {
      if (f.isEvent) return; // ignore stray events on this socket
      if (!done.isCompleted) {
        done.complete(f.payload);
        sub.cancel();
      }
    }, onError: (Object e) {
      if (!done.isCompleted) done.completeError(e);
    });
    _socket.add(_encode(type, payload));
    return done.future;
  }

  /// Runs one or more Sway commands (e.g. `workspace number 2`,
  /// `[con_id=42] fullscreen enable`). Returns true if every sub-command
  /// reported success.
  Future<bool> runCommand(String command) async {
    final reply = await _request(SwayMsgType.runCommand, command);
    final results = jsonDecode(reply);
    if (results is List) {
      return results.every((r) => r is Map && r['success'] == true);
    }
    return false;
  }

  /// Returns the full window tree as a decoded JSON map.
  Future<Map<String, dynamic>> getTree() async {
    final reply = await _request(SwayMsgType.getTree);
    return jsonDecode(reply) as Map<String, dynamic>;
  }

  Future<void> close() => _socket.close();
}

/// Event subscription connection (its own socket, per i3 IPC recommendation).
class SwayEventClient {
  SwayEventClient._(this._socket);

  final Socket _socket;
  final _windows = StreamController<SwayWindowEvent>.broadcast();
  final _shutdown = StreamController<void>.broadcast();

  Stream<SwayWindowEvent> get onWindow => _windows.stream;
  Stream<void> get onShutdown => _shutdown.stream;

  static Future<SwayEventClient> subscribe(
    List<String> events, [
    String? socketPath,
  ]) async {
    final path = socketPath ?? resolveSwaySocketPath();
    if (path == null) {
      throw StateError('SWAYSOCK not set and no sway-ipc socket found');
    }
    final socket = await Socket.connect(
        InternetAddress(path, type: InternetAddressType.unix), 0);
    final client = SwayEventClient._(socket);
    final parser = _FrameParser();
    socket.listen(
      (chunk) {
        for (final f in parser.add(chunk)) {
          client._dispatch(f);
        }
      },
      onDone: () => client._shutdown.add(null),
      onError: (Object e) => client._shutdown.addError(e),
    );
    socket.add(_encode(SwayMsgType.subscribe, jsonEncode(events)));
    return client;
  }

  void _dispatch(_Frame f) {
    if (!f.isEvent) return; // the SUBSCRIBE ack reply
    if (f.eventType == _windowEventType) {
      final obj = jsonDecode(f.payload) as Map<String, dynamic>;
      final change = obj['change'] as String? ?? '';
      final container = (obj['container'] as Map?)?.cast<String, dynamic>();
      if (container != null) {
        _windows.add(SwayWindowEvent(change, container));
      }
    }
  }

  Future<void> close() async {
    await _socket.close();
    await _windows.close();
    await _shutdown.close();
  }
}

/// Pure helpers to search a decoded Sway tree.
class SwayTree {
  const SwayTree._();

  /// Depth-first search for the first container whose `pid` is in [pids].
  /// Sway reports `pid` on the top-level window node; since we launch each app
  /// in its own process group, matching any PID in the group's tree is enough.
  static Map<String, dynamic>? findByPids(
    Map<String, dynamic> tree,
    Set<int> pids,
  ) {
    final stack = <Map<String, dynamic>>[tree];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final pid = node['pid'];
      if (pid is int && pids.contains(pid)) return node;
      for (final key in const ['nodes', 'floating_nodes']) {
        final children = node[key];
        if (children is List) {
          for (final c in children) {
            if (c is Map) stack.add(c.cast<String, dynamic>());
          }
        }
      }
    }
    return null;
  }

  /// Collects every con_id currently in the tree (used by crash recovery to
  /// reconcile the registry with reality, §6.13).
  static Set<int> allConIds(Map<String, dynamic> tree) {
    final ids = <int>{};
    final stack = <Map<String, dynamic>>[tree];
    while (stack.isNotEmpty) {
      final node = stack.removeLast();
      final id = node['id'];
      if (id is int && node['pid'] != null) ids.add(id);
      for (final key in const ['nodes', 'floating_nodes']) {
        final children = node[key];
        if (children is List) {
          for (final c in children) {
            if (c is Map) stack.add(c.cast<String, dynamic>());
          }
        }
      }
    }
    return ids;
  }
}
