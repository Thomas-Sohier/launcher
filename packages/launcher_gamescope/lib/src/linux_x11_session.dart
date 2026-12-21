// Implémentation FFI de [X11Session] sur libX11.so.6 (Linux 64 bits).
//
// Deux connexions X distinctes : celle de l'isolate courant sert aux
// requêtes (propriétés, liste des fenêtres), celle d'un isolate dédié lit les
// événements — Xlib n'est pas thread-safe, une connexion n'est donc jamais
// partagée. La bibliothèque n'est chargée qu'à l'appel de [LinuxX11Session.open].

import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'x11_session.dart';

// Constantes Xlib (X.h).
const int _xaCardinal = 6;
const int _propModeReplace = 0;
const int _propertyChangeMask = 1 << 22;
const int _substructureNotifyMask = 1 << 19;
const int _createNotify = 16;
const int _destroyNotify = 17;
const int _propertyNotify = 28;
const int _xEventBytes = 192; // sizeof(XEvent) sur LP64.
const int _maxCardinals = 1024;

typedef _OpenDisplayC = Pointer<Void> Function(Pointer<Utf8>);
typedef _OpenDisplayD = Pointer<Void> Function(Pointer<Utf8>);
typedef _DisplayIntC = Int32 Function(Pointer<Void>);
typedef _DisplayIntD = int Function(Pointer<Void>);
typedef _DisplayWindowC = Uint64 Function(Pointer<Void>);
typedef _DisplayWindowD = int Function(Pointer<Void>);
typedef _InternAtomC = Uint64 Function(Pointer<Void>, Pointer<Utf8>, Int32);
typedef _InternAtomD = int Function(Pointer<Void>, Pointer<Utf8>, int);
typedef _GetAtomNameC = Pointer<Utf8> Function(Pointer<Void>, Uint64);
typedef _GetAtomNameD = Pointer<Utf8> Function(Pointer<Void>, int);
typedef _FreeC = Int32 Function(Pointer<Void>);
typedef _FreeD = int Function(Pointer<Void>);
typedef _SyncC = Int32 Function(Pointer<Void>, Int32);
typedef _SyncD = int Function(Pointer<Void>, int);
typedef _SelectInputC = Int32 Function(Pointer<Void>, Uint64, Int64);
typedef _SelectInputD = int Function(Pointer<Void>, int, int);
typedef _NextEventC = Int32 Function(Pointer<Void>, Pointer<Uint8>);
typedef _NextEventD = int Function(Pointer<Void>, Pointer<Uint8>);
typedef _ChangePropertyC = Int32 Function(
  Pointer<Void>,
  Uint64,
  Uint64,
  Uint64,
  Int32,
  Int32,
  Pointer<Int64>,
  Int32,
);
typedef _ChangePropertyD = int Function(
  Pointer<Void>,
  int,
  int,
  int,
  int,
  int,
  Pointer<Int64>,
  int,
);
typedef _GetPropertyC = Int32 Function(
  Pointer<Void>,
  Uint64,
  Uint64,
  Int64,
  Int64,
  Int32,
  Uint64,
  Pointer<Uint64>,
  Pointer<Int32>,
  Pointer<Uint64>,
  Pointer<Uint64>,
  Pointer<Pointer<Uint8>>,
);
typedef _GetPropertyD = int Function(
  Pointer<Void>,
  int,
  int,
  int,
  int,
  int,
  int,
  Pointer<Uint64>,
  Pointer<Int32>,
  Pointer<Uint64>,
  Pointer<Uint64>,
  Pointer<Pointer<Uint8>>,
);
typedef _QueryTreeC = Int32 Function(
  Pointer<Void>,
  Uint64,
  Pointer<Uint64>,
  Pointer<Uint64>,
  Pointer<Pointer<Uint64>>,
  Pointer<Uint32>,
);
typedef _QueryTreeD = int Function(
  Pointer<Void>,
  int,
  Pointer<Uint64>,
  Pointer<Uint64>,
  Pointer<Pointer<Uint64>>,
  Pointer<Uint32>,
);
typedef _PollC = Int32 Function(Pointer<Uint8>, Uint64, Int32);
typedef _PollD = int Function(Pointer<Uint8>, int, int);
typedef _ErrorHandlerC = Void Function(Pointer<Void>, Pointer<Void>);
typedef _SetErrorHandlerC = Pointer<Void> Function(Pointer<Void>);
typedef _SetErrorHandlerD = Pointer<Void> Function(Pointer<Void>);

/// Erreur X asynchrone (ex. BadWindow sur une fenêtre détruite entre-temps) :
/// le gestionnaire par défaut de Xlib quitterait le processus, on l'ignore et
/// on laisse la requête suivante échouer proprement.
///
/// `XSetErrorHandler` est global au processus : Xlib peut appeler ce rappel
/// depuis le thread de l'autre isolate (événements). Un `Pointer.fromFunction`
/// ferait alors abandonner la VM (« Cannot invoke native callback from a
/// different isolate ») ; un `NativeCallable.listener` est appelable de
/// n'importe quel thread. Il ne renvoie rien : Xlib ignore la valeur de retour
/// du gestionnaire. Jamais fermé : Xlib peut le rappeler jusqu'à la fin.
final NativeCallable<_ErrorHandlerC> _ignoreXError =
    NativeCallable<_ErrorHandlerC>.listener(
  (Pointer<Void> display, Pointer<Void> event) {},
);

class _Xlib {
  _Xlib._(DynamicLibrary lib)
      : openDisplay = lib.lookupFunction<_OpenDisplayC, _OpenDisplayD>(
          'XOpenDisplay',
        ),
        closeDisplay = lib.lookupFunction<_DisplayIntC, _DisplayIntD>(
          'XCloseDisplay',
        ),
        defaultRoot = lib.lookupFunction<_DisplayWindowC, _DisplayWindowD>(
          'XDefaultRootWindow',
        ),
        connectionNumber = lib.lookupFunction<_DisplayIntC, _DisplayIntD>(
          'XConnectionNumber',
        ),
        pending = lib.lookupFunction<_DisplayIntC, _DisplayIntD>('XPending'),
        internAtom = lib.lookupFunction<_InternAtomC, _InternAtomD>(
          'XInternAtom',
        ),
        getAtomName = lib.lookupFunction<_GetAtomNameC, _GetAtomNameD>(
          'XGetAtomName',
        ),
        free = lib.lookupFunction<_FreeC, _FreeD>('XFree'),
        sync = lib.lookupFunction<_SyncC, _SyncD>('XSync'),
        selectInput = lib.lookupFunction<_SelectInputC, _SelectInputD>(
          'XSelectInput',
        ),
        nextEvent = lib.lookupFunction<_NextEventC, _NextEventD>('XNextEvent'),
        changeProperty = lib.lookupFunction<_ChangePropertyC, _ChangePropertyD>(
          'XChangeProperty',
        ),
        getProperty = lib.lookupFunction<_GetPropertyC, _GetPropertyD>(
          'XGetWindowProperty',
        ),
        queryTree = lib.lookupFunction<_QueryTreeC, _QueryTreeD>('XQueryTree'),
        setErrorHandler =
            lib.lookupFunction<_SetErrorHandlerC, _SetErrorHandlerD>(
          'XSetErrorHandler',
        ),
        poll = DynamicLibrary.process().lookupFunction<_PollC, _PollD>('poll');

  static _Xlib load() {
    if (!Platform.isLinux) {
      throw const X11Exception('libX11 is only available on Linux');
    }
    try {
      return _Xlib._(DynamicLibrary.open('libX11.so.6'));
    } on ArgumentError catch (e) {
      throw X11Exception('cannot load libX11.so.6: $e');
    }
  }

  final _OpenDisplayD openDisplay;
  final _DisplayIntD closeDisplay;
  final _DisplayWindowD defaultRoot;
  final _DisplayIntD connectionNumber;
  final _DisplayIntD pending;
  final _InternAtomD internAtom;
  final _GetAtomNameD getAtomName;
  final _FreeD free;
  final _SyncD sync;
  final _SelectInputD selectInput;
  final _NextEventD nextEvent;
  final _ChangePropertyD changeProperty;
  final _GetPropertyD getProperty;
  final _QueryTreeD queryTree;
  final _SetErrorHandlerD setErrorHandler;
  final _PollD poll;
}

/// Une connexion X (affichage [display], `$DISPLAY` par défaut) et ses
/// opérations synchrones.
class _XConnection {
  _XConnection._(this._x, this._display) : root = _x.defaultRoot(_display);

  factory _XConnection.open(String? name) {
    final x = _Xlib.load();
    x.setErrorHandler(_ignoreXError.nativeFunction.cast<Void>());
    final display = using((arena) {
      return x.openDisplay(
        name == null ? nullptr : name.toNativeUtf8(allocator: arena),
      );
    });
    if (display == nullptr) {
      throw X11Exception('XOpenDisplay(${name ?? r'$DISPLAY'}) failed');
    }
    return _XConnection._(x, display);
  }

  final _Xlib _x;
  final Pointer<Void> _display;
  final int root;
  final Map<String, int> _atoms = {};
  bool _closed = false;

  int atom(String name) => _atoms[name] ??= using((arena) {
        return _x.internAtom(_display, name.toNativeUtf8(allocator: arena), 0);
      });

  String? atomName(int atom) {
    final ptr = _x.getAtomName(_display, atom);
    if (ptr == nullptr) return null;
    final name = ptr.toDartString();
    _x.free(ptr.cast());
    return name;
  }

  List<int>? readCardinals(int window, String property) => using((arena) {
        final type = arena<Uint64>();
        final format = arena<Int32>();
        final count = arena<Uint64>();
        final remaining = arena<Uint64>();
        final data = arena<Pointer<Uint8>>();
        final status = _x.getProperty(
          _display,
          window,
          atom(property),
          0,
          _maxCardinals,
          0,
          _xaCardinal,
          type,
          format,
          count,
          remaining,
          data,
        );
        if (status != 0) {
          throw X11Exception('XGetWindowProperty($property) status $status');
        }
        final buffer = data.value;
        if (buffer == nullptr) return null;
        try {
          if (type.value != _xaCardinal || format.value != 32) return null;
          // Format 32 : un `long` (8 octets sur LP64) par élément.
          final longs = buffer.cast<Int64>();
          return [for (var i = 0; i < count.value; i++) longs[i]];
        } finally {
          _x.free(buffer.cast());
        }
      });

  void writeCardinals(int window, String property, List<int> values) {
    using((arena) {
      final data = arena<Int64>(values.isEmpty ? 1 : values.length);
      for (var i = 0; i < values.length; i++) {
        data[i] = values[i];
      }
      _x.changeProperty(
        _display,
        window,
        atom(property),
        _xaCardinal,
        32,
        _propModeReplace,
        data,
        values.length,
      );
      _x.sync(_display, 0);
    });
  }

  List<int> children() => using((arena) {
        final rootReturn = arena<Uint64>();
        final parentReturn = arena<Uint64>();
        final list = arena<Pointer<Uint64>>();
        final count = arena<Uint32>();
        final status = _x.queryTree(
          _display,
          root,
          rootReturn,
          parentReturn,
          list,
          count,
        );
        if (status == 0) throw const X11Exception('XQueryTree failed');
        final buffer = list.value;
        if (buffer == nullptr) return const <int>[];
        try {
          return [for (var i = 0; i < count.value; i++) buffer[i]];
        } finally {
          _x.free(buffer.cast());
        }
      });

  void selectEvents(int window, int mask) {
    _x.selectInput(_display, window, mask);
    _x.sync(_display, 0);
  }

  /// Bloque au plus [timeoutMs] ms jusqu'à ce que des événements soient lisibles.
  bool waitForEvents(int timeoutMs) {
    if (_x.pending(_display) > 0) return true;
    return using((arena) {
      // struct pollfd { int fd; short events; short revents; } = 8 octets.
      final pfd = arena<Uint8>(8);
      pfd.cast<Int32>().value = _x.connectionNumber(_display);
      pfd.elementAt16(4).value = 1; // POLLIN
      pfd.elementAt16(6).value = 0;
      return _x.poll(pfd, 1, timeoutMs) > 0 || _x.pending(_display) > 0;
    });
  }

  /// Vide la file d'événements et appelle [onEvent] pour ceux qui nous
  /// intéressent (type, fenêtre concernée, atome éventuel).
  void drainEvents(void Function(int type, int window, int atom) onEvent) {
    using((arena) {
      final event = arena<Uint8>(_xEventBytes);
      while (_x.pending(_display) > 0) {
        _x.nextEvent(_display, event);
        final type = event.cast<Int32>().value;
        // XCreateWindowEvent / XDestroyWindowEvent : `window` à l'offset 40 ;
        // XPropertyEvent : `window` à l'offset 32, `atom` à l'offset 40.
        switch (type) {
          case _createNotify || _destroyNotify:
            onEvent(type, event.elementAt64(40).value, 0);
          case _propertyNotify:
            onEvent(
              type,
              event.elementAt64(32).value,
              event.elementAt64(40).value,
            );
        }
      }
    });
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _x.closeDisplay(_display);
  }
}

extension on Pointer<Uint8> {
  Pointer<Uint16> elementAt16(int byteOffset) =>
      Pointer<Uint16>.fromAddress(address + byteOffset);

  Pointer<Uint64> elementAt64(int byteOffset) =>
      Pointer<Uint64>.fromAddress(address + byteOffset);
}

// --- Isolate d'événements ----------------------------------------------------

const String _msgReady = 'ready';
const String _msgError = 'error';
const String _msgEvent = 'event';
const String _cmdStop = 'stop';

void _eventsMain((SendPort, String?) args) {
  final (out, display) = args;
  final commands = ReceivePort();
  _XConnection connection;
  try {
    connection = _XConnection.open(display);
  } on Object catch (e) {
    out.send([_msgError, '$e']);
    return;
  }
  out.send([_msgReady, commands.sendPort]);
  var stopped = false;
  commands.listen((message) {
    if (message == _cmdStop) stopped = true;
  });

  void watch(int window) =>
      connection.selectEvents(window, _propertyChangeMask);

  connection.selectEvents(
    connection.root,
    _substructureNotifyMask | _propertyChangeMask,
  );
  try {
    for (final child in connection.children()) {
      watch(child);
    }
  } on Object catch (_) {
    // Fenêtre disparue entre-temps : les événements suivants rattraperont.
  }

  Future(() async {
    while (!stopped) {
      if (connection.waitForEvents(100)) {
        connection.drainEvents((type, window, atom) {
          switch (type) {
            case _createNotify:
              watch(window);
              out.send([_msgEvent, X11EventKind.windowCreated.index, window]);
            case _destroyNotify:
              out.send([_msgEvent, X11EventKind.windowDestroyed.index, window]);
            case _propertyNotify:
              out.send([
                _msgEvent,
                X11EventKind.propertyChanged.index,
                window,
                connection.atomName(atom),
              ]);
          }
        });
      }
      // Rend la main pour traiter la commande d'arrêt.
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    connection.close();
    commands.close();
    out.send(null);
  });
}

/// Session X11 réelle. Les opérations sont synchrones côté Xlib ; l'API est
/// asynchrone pour rester interchangeable avec d'autres implémentations.
class LinuxX11Session implements X11Session {
  LinuxX11Session._(this._connection, this._events, this._stopPort);

  /// Ouvre [display] (ex. `:1`, `$DISPLAY` par défaut) et démarre la lecture
  /// des événements. Lève [X11Exception] hors Linux, sans libX11 ou sans
  /// serveur joignable.
  static Future<LinuxX11Session> open({String? display}) async {
    final connection = _XConnection.open(display);
    final fromIsolate = ReceivePort();
    final controller = StreamController<X11Event>.broadcast();
    final ready = Completer<SendPort>();
    final isolate =
        await Isolate.spawn(_eventsMain, (fromIsolate.sendPort, display));
    fromIsolate.listen((dynamic message) {
      if (message == null) {
        fromIsolate.close();
        isolate.kill();
        return;
      }
      final list = message as List<Object?>;
      switch (list[0]) {
        case _msgReady:
          ready.complete(list[1]! as SendPort);
        case _msgError:
          if (!ready.isCompleted) {
            ready.completeError(X11Exception(list[1]! as String));
          }
        case _msgEvent:
          controller.add(
            X11Event(
              X11EventKind.values[list[1]! as int],
              list[2]! as int,
              property: list.length > 3 ? list[3] as String? : null,
            ),
          );
      }
    });
    try {
      final stop = await ready.future;
      return LinuxX11Session._(connection, controller, stop);
    } catch (_) {
      connection.close();
      fromIsolate.close();
      isolate.kill();
      await controller.close();
      rethrow;
    }
  }

  final _XConnection _connection;
  final StreamController<X11Event> _events;
  final SendPort _stopPort;

  @override
  int get rootWindow => _connection.root;

  @override
  Stream<X11Event> get events => _events.stream;

  @override
  Future<List<X11Window>> listWindows() async => [
        for (final id in _connection.children())
          X11Window(id: id, pid: _pidOf(id)),
      ];

  int? _pidOf(int window) {
    final values = _connection.readCardinals(window, '_NET_WM_PID');
    return values == null || values.isEmpty ? null : values.first;
  }

  @override
  Future<List<int>?> readCardinals(int window, String property) async =>
      _connection.readCardinals(window, property);

  @override
  Future<void> writeCardinals(
    int window,
    String property,
    List<int> values,
  ) async =>
      _connection.writeCardinals(window, property, values);

  @override
  Future<void> close() async {
    _stopPort.send(_cmdStop);
    _connection.close();
    await _events.close();
  }
}
