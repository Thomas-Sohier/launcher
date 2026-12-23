// Une connexion X et ses opérations synchrones. Xlib n'est pas thread-safe :
// une connexion ne quitte jamais l'isolate qui l'a ouverte.

import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:launcher_gamescope/src/x11_session.dart';
import 'package:launcher_gamescope/src/xlib.dart';

// Constantes Xlib (X.h).
const int _xaCardinal = 6;
const int _propModeReplace = 0;
const int propertyChangeMask = 1 << 22;
const int substructureNotifyMask = 1 << 19;
const int createNotify = 16;
const int destroyNotify = 17;
const int propertyNotify = 28;
const int _xEventBytes = 192; // sizeof(XEvent) sur LP64.
const int _maxCardinals = 1024;

/// Opérations X11 synchrones utilisées par le worker isolate.
abstract interface class X11WorkerConnection {
  int get root;
  int get fd;
  List<int> children();
  List<int>? readCardinals(int window, String property);
  void writeCardinals(int window, String property, List<int> values);
  void selectEvents(int window, int mask);
  String? atomName(int atom);
  void drainEvents(void Function(int type, int window, int atom) onEvent);
  void close();
}

/// Une connexion X (affichage [display], `$DISPLAY` par défaut) et ses
/// opérations synchrones.
class XConnection implements X11WorkerConnection {
  XConnection.fromXlib(this._x, this._handle) : root = _x.defaultRoot(_handle);

  factory XConnection.open(String? name) {
    final x = Xlib.load();
    x.setErrorHandler(ignoreXError.nativeFunction.cast<Void>());
    final display = using((arena) {
      return x.openDisplay(
        name == null ? nullptr : name.toNativeUtf8(allocator: arena),
      );
    });
    if (display == nullptr) {
      throw X11Exception('XOpenDisplay(${name ?? r'$DISPLAY'}) failed');
    }
    return XConnection.fromXlib(x, display);
  }

  final Xlib _x;
  final Pointer<Void> _handle;
  @override
  final int root;
  final Map<String, int> _atoms = {};
  final Map<int, String> _atomNames = {};
  bool _closed = false;

  /// Xlib libère le `Display` à la fermeture : s'en servir ensuite lirait de
  /// la mémoire rendue.
  Pointer<Void> get _display =>
      _closed ? throw const X11Exception('X11 connection is closed') : _handle;

  int atom(String name) {
    final cached = _atoms[name];
    if (cached != null) return cached;
    final value = using((arena) {
      return _x.internAtom(_display, name.toNativeUtf8(allocator: arena), 0);
    });
    _atoms[name] = value;
    if (value != 0) _atomNames[value] = name;
    return value;
  }

  @override
  String? atomName(int atom) {
    if (atom == 0) return null;
    final cached = _atomNames[atom];
    if (cached != null) return cached;
    final ptr = _x.getAtomName(_display, atom);
    if (ptr == nullptr) return null;
    final name = ptr.toDartString();
    _x.free(ptr.cast());
    _atomNames[atom] = name;
    _atoms.putIfAbsent(name, () => atom);
    return name;
  }

  @override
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
          // Format 32 : un `unsigned long` (8 octets sur LP64) par élément.
          final longs = buffer.cast<Uint64>();
          return [for (var i = 0; i < count.value; i++) longs[i]];
        } finally {
          _x.free(buffer.cast());
        }
      });

  @override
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

  @override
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

  void flush() => _x.flush(_display);

  @override
  void selectEvents(int window, int mask) {
    _x.selectInput(_display, window, mask);
    flush();
  }

  /// Lisible quand le serveur a envoyé quelque chose ; [drainEvents] doit
  /// avoir vidé la file avant d'attendre dessus.
  @override
  int get fd => _x.connectionNumber(_display);

  /// Vide la file d'événements et appelle [onEvent] pour ceux qui nous
  /// intéressent (type, fenêtre concernée, atome éventuel).
  @override
  void drainEvents(void Function(int type, int window, int atom) onEvent) {
    using((arena) {
      final event = arena<Uint8>(_xEventBytes);
      while (_x.pending(_display) > 0) {
        _x.nextEvent(_display, event);
        final type = event.cast<Int32>().value;
        // XCreateWindowEvent / XDestroyWindowEvent : `window` à l'offset 40 ;
        // XPropertyEvent : `window` à l'offset 32, `atom` à l'offset 40.
        switch (type) {
          case createNotify || destroyNotify:
            onEvent(type, event.elementAt64(40).value, 0);
          case propertyNotify:
            onEvent(
              type,
              event.elementAt64(32).value,
              event.elementAt64(40).value,
            );
        }
      }
    });
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _x.closeDisplay(_handle);
  }
}

extension on Pointer<Uint8> {
  Pointer<Uint64> elementAt64(int byteOffset) =>
      Pointer<Uint64>.fromAddress(address + byteOffset);
}
