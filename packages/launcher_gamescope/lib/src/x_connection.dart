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
const int _xkShiftL = 0xffe1;
const int _xkShiftR = 0xffe2;
const int _maxScratchKeycodes = 4;

/// Opérations X11 synchrones utilisées par le worker isolate.
abstract interface class X11WorkerConnection {
  int get root;
  int get fd;
  bool get supportsKeyInjection;
  List<int> children();
  List<int>? readCardinals(int window, String property);
  int? clientPid(int window);
  void writeCardinals(int window, String property, List<int> values);
  void sendKeysym(int keysym);
  void selectEvents(int window, int mask);
  String? atomName(int atom);
  void drainEvents(void Function(int type, int window, int atom) onEvent);
  void close();
}

/// Une connexion X (affichage [display], `$DISPLAY` par défaut) et ses
/// opérations synchrones.
class XConnection implements X11WorkerConnection {
  XConnection.fromXlib(this._x, this._handle, {XRes? xres, XTest? xtest})
      : _xres = xres ?? XRes.tryLoad(),
        _xtest = xtest ?? XTest.tryLoad(),
        root = _x.defaultRoot(_handle);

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
  final XRes? _xres;
  final XTest? _xtest;
  final Pointer<Void> _handle;
  @override
  final int root;
  final Map<String, int> _atoms = {};
  final Map<int, String> _atomNames = {};
  final List<int> _scratchKeycodes = [];
  int _nextScratchIndex = 0;
  bool _closed = false;

  @override
  bool get supportsKeyInjection => _xtest != null;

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
  int? clientPid(int window) {
    final xres = _xres;
    if (xres == null) return null;
    return using((arena) {
      final spec = arena<XResClientIdSpec>();
      spec.ref
        ..client = window
        ..mask = XRes.clientIdLocalClientPidMask;
      final numIds = arena<Int64>();
      final ids = arena<Pointer<XResClientIdValue>>();
      final status = xres.queryClientIds(_display, 1, spec, numIds, ids);
      if (status != 0 || numIds.value <= 0 || ids.value == nullptr) {
        return null;
      }
      try {
        for (var i = 0; i < numIds.value; i++) {
          final pid = xres.getClientPid(ids.value + i);
          if (pid > 0) return pid;
        }
        return null;
      } finally {
        xres.clientIdsDestroy(numIds.value, ids.value);
      }
    });
  }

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
  void sendKeysym(int keysym) {
    final xtest = _xtest;
    if (xtest == null) {
      throw const X11Exception('XTest extension (libXtst.so.6) is unavailable');
    }
    if (keysym == 0) return;

    final display = _display;
    final (keycode, shifted) = _resolveKeycode(display, keysym);
    var shiftKeycode = shifted ? _x.keysymToKeycode(display, _xkShiftL) : 0;
    if (shifted && shiftKeycode == 0) {
      shiftKeycode = _x.keysymToKeycode(display, _xkShiftR);
    }

    if (shifted && shiftKeycode != 0) {
      xtest.fakeKeyEvent(display, shiftKeycode, 1, 0);
    }
    xtest.fakeKeyEvent(display, keycode, 1, 0);
    xtest.fakeKeyEvent(display, keycode, 0, 0);
    if (shifted && shiftKeycode != 0) {
      xtest.fakeKeyEvent(display, shiftKeycode, 0, 0);
    }
    _x.flush(display);
  }

  /// Cherche [keysym] dans le keymap actif (colonne 0 sans Shift, colonne 1
  /// avec Shift). S'il est absent, réaffecte un keycode inutilisé depuis un
  /// petit pool tournant afin de ne pas démaper une touche encore en cours de
  /// traitement côté application.
  (int, bool) _resolveKeycode(Pointer<Void> display, int keysym) =>
      using((arena) {
        final minPtr = arena<Int32>();
        final maxPtr = arena<Int32>();
        _x.displayKeycodes(display, minPtr, maxPtr);
        final minCode = minPtr.value;
        final maxCode = maxPtr.value;
        final count = maxCode - minCode + 1;
        if (count <= 0) {
          throw const X11Exception('XDisplayKeycodes returned an empty range');
        }

        final stridePtr = arena<Int32>();
        final mapping = _x.getKeyboardMapping(
          display,
          minCode,
          count,
          stridePtr,
        );
        if (mapping == nullptr) {
          throw const X11Exception('XGetKeyboardMapping failed');
        }
        final stride = stridePtr.value;
        if (stride <= 0) {
          _x.free(mapping.cast());
          throw const X11Exception('XGetKeyboardMapping returned zero stride');
        }

        try {
          int? shiftedMatch;
          for (var i = 0; i < count; i++) {
            final base = i * stride;
            if (mapping[base] == keysym) {
              return (minCode + i, false);
            }
            if (stride >= 2 &&
                shiftedMatch == null &&
                mapping[base + 1] == keysym) {
              shiftedMatch = minCode + i;
            }
          }
          if (shiftedMatch != null) {
            return (shiftedMatch, true);
          }

          final scratch = _pickScratchKeycode(
            mapping,
            minCode,
            count,
            stride,
          );
          if (scratch == null) {
            throw X11Exception(
              'no unused keycode available for keysym '
              '0x${keysym.toRadixString(16)}',
            );
          }
          final sym = arena<Uint64>()..value = keysym;
          _x.changeKeyboardMapping(display, scratch, 1, sym, 1);
          _x.sync(display, 0);
          return (scratch, false);
        } finally {
          _x.free(mapping.cast());
        }
      });

  int? _pickScratchKeycode(
    Pointer<Uint64> mapping,
    int minCode,
    int count,
    int stride,
  ) {
    if (_scratchKeycodes.length < _maxScratchKeycodes) {
      for (var i = count - 1; i >= 0; i--) {
        final keycode = minCode + i;
        if (_scratchKeycodes.contains(keycode)) continue;
        final base = i * stride;
        var unused = true;
        for (var col = 0; col < stride; col++) {
          if (mapping[base + col] != 0) {
            unused = false;
            break;
          }
        }
        if (unused) {
          _scratchKeycodes.add(keycode);
          return keycode;
        }
      }
    }
    if (_scratchKeycodes.isEmpty) return null;
    final keycode =
        _scratchKeycodes[_nextScratchIndex % _scratchKeycodes.length];
    _nextScratchIndex = (_nextScratchIndex + 1) % _scratchKeycodes.length;
    return keycode;
  }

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
    if (_scratchKeycodes.isNotEmpty) {
      using((arena) {
        final sym = arena<Uint64>()..value = 0; // NoSymbol
        for (final keycode in _scratchKeycodes) {
          _x.changeKeyboardMapping(_handle, keycode, 1, sym, 1);
        }
        _x.sync(_handle, 0);
      });
      _scratchKeycodes.clear();
    }
    _x.closeDisplay(_handle);
  }
}

extension on Pointer<Uint8> {
  Pointer<Uint64> elementAt64(int byteOffset) =>
      Pointer<Uint64>.fromAddress(address + byteOffset);
}
