// Liaisons FFI vers libX11.so.6 (Linux 64 bits), sans logique.

import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';

import 'x11_session.dart';

typedef _OpenDisplayC = Pointer<Void> Function(Pointer<Utf8>);
typedef OpenDisplayD = Pointer<Void> Function(Pointer<Utf8>);
typedef _DisplayIntC = Int32 Function(Pointer<Void>);
typedef DisplayIntD = int Function(Pointer<Void>);
typedef _DisplayWindowC = Uint64 Function(Pointer<Void>);
typedef DisplayWindowD = int Function(Pointer<Void>);
typedef _InternAtomC = Uint64 Function(Pointer<Void>, Pointer<Utf8>, Int32);
typedef InternAtomD = int Function(Pointer<Void>, Pointer<Utf8>, int);
typedef _GetAtomNameC = Pointer<Utf8> Function(Pointer<Void>, Uint64);
typedef GetAtomNameD = Pointer<Utf8> Function(Pointer<Void>, int);
typedef _FreeC = Int32 Function(Pointer<Void>);
typedef FreeD = int Function(Pointer<Void>);
typedef _SyncC = Int32 Function(Pointer<Void>, Int32);
typedef SyncD = int Function(Pointer<Void>, int);
typedef _SelectInputC = Int32 Function(Pointer<Void>, Uint64, Int64);
typedef SelectInputD = int Function(Pointer<Void>, int, int);
typedef _NextEventC = Int32 Function(Pointer<Void>, Pointer<Uint8>);
typedef NextEventD = int Function(Pointer<Void>, Pointer<Uint8>);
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
typedef ChangePropertyD = int Function(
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
typedef GetPropertyD = int Function(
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
typedef QueryTreeD = int Function(
  Pointer<Void>,
  int,
  Pointer<Uint64>,
  Pointer<Uint64>,
  Pointer<Pointer<Uint64>>,
  Pointer<Uint32>,
);
typedef _PollC = Int32 Function(Pointer<Uint8>, Uint64, Int32);
typedef PollD = int Function(Pointer<Uint8>, int, int);
typedef ErrorHandlerC = Void Function(Pointer<Void>, Pointer<Void>);
typedef _SetErrorHandlerC = Pointer<Void> Function(Pointer<Void>);
typedef SetErrorHandlerD = Pointer<Void> Function(Pointer<Void>);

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
final NativeCallable<ErrorHandlerC> ignoreXError =
    NativeCallable<ErrorHandlerC>.listener(
  (Pointer<Void> display, Pointer<Void> event) {},
);

class Xlib {
  Xlib._(DynamicLibrary lib)
      : openDisplay = lib.lookupFunction<_OpenDisplayC, OpenDisplayD>(
          'XOpenDisplay',
        ),
        closeDisplay = lib.lookupFunction<_DisplayIntC, DisplayIntD>(
          'XCloseDisplay',
        ),
        defaultRoot = lib.lookupFunction<_DisplayWindowC, DisplayWindowD>(
          'XDefaultRootWindow',
        ),
        connectionNumber = lib.lookupFunction<_DisplayIntC, DisplayIntD>(
          'XConnectionNumber',
        ),
        pending = lib.lookupFunction<_DisplayIntC, DisplayIntD>('XPending'),
        internAtom = lib.lookupFunction<_InternAtomC, InternAtomD>(
          'XInternAtom',
        ),
        getAtomName = lib.lookupFunction<_GetAtomNameC, GetAtomNameD>(
          'XGetAtomName',
        ),
        free = lib.lookupFunction<_FreeC, FreeD>('XFree'),
        sync = lib.lookupFunction<_SyncC, SyncD>('XSync'),
        selectInput = lib.lookupFunction<_SelectInputC, SelectInputD>(
          'XSelectInput',
        ),
        nextEvent = lib.lookupFunction<_NextEventC, NextEventD>('XNextEvent'),
        changeProperty = lib.lookupFunction<_ChangePropertyC, ChangePropertyD>(
          'XChangeProperty',
        ),
        getProperty = lib.lookupFunction<_GetPropertyC, GetPropertyD>(
          'XGetWindowProperty',
        ),
        queryTree = lib.lookupFunction<_QueryTreeC, QueryTreeD>('XQueryTree'),
        setErrorHandler =
            lib.lookupFunction<_SetErrorHandlerC, SetErrorHandlerD>(
          'XSetErrorHandler',
        ),
        poll = DynamicLibrary.process().lookupFunction<_PollC, PollD>('poll');

  static Xlib load() {
    if (!Platform.isLinux) {
      throw const X11Exception('libX11 is only available on Linux');
    }
    try {
      return Xlib._(DynamicLibrary.open('libX11.so.6'));
    } on ArgumentError catch (e) {
      throw X11Exception('cannot load libX11.so.6: $e');
    }
  }

  final OpenDisplayD openDisplay;
  final DisplayIntD closeDisplay;
  final DisplayWindowD defaultRoot;
  final DisplayIntD connectionNumber;
  final DisplayIntD pending;
  final InternAtomD internAtom;
  final GetAtomNameD getAtomName;
  final FreeD free;
  final SyncD sync;
  final SelectInputD selectInput;
  final NextEventD nextEvent;
  final ChangePropertyD changeProperty;
  final GetPropertyD getProperty;
  final QueryTreeD queryTree;
  final SetErrorHandlerD setErrorHandler;
  final PollD poll;
}
