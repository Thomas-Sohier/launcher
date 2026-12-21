// Une connexion X et ses opérations synchrones. Xlib n'est pas thread-safe :
// une connexion ne quitte jamais l'isolate qui l'a ouverte.

import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'x11_session.dart';
import 'xlib.dart';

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

/// Une connexion X (affichage [display], `$DISPLAY` par défaut) et ses
/// opérations synchrones.
class XConnection {
  XConnection._(this._x, this._handle) : root = _x.defaultRoot(_handle);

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
    return XConnection._(x, display);
  }

  final Xlib _x;
  final Pointer<Void> _handle;
  final int root;
  final Map<String, int> _atoms = {};
  bool _closed = false;

  /// Xlib libère le `Display` à la fermeture : s'en servir ensuite lirait de
  /// la mémoire rendue.
  Pointer<Void> get _display =>
      _closed ? throw const X11Exception('X11 connection is closed') : _handle;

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

  void close() {
    if (_closed) return;
    _closed = true;
    _x.closeDisplay(_handle);
  }
}

extension on Pointer<Uint8> {
  Pointer<Uint16> elementAt16(int byteOffset) =>
      Pointer<Uint16>.fromAddress(address + byteOffset);

  Pointer<Uint64> elementAt64(int byteOffset) =>
      Pointer<Uint64>.fromAddress(address + byteOffset);
}
