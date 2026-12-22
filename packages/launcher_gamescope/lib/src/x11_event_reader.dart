// Lecture des événements X sur un isolate dédié, avec sa propre connexion.

import 'dart:async';
import 'dart:isolate';

import 'package:launcher_gamescope/src/x11_session.dart';
import 'package:launcher_gamescope/src/x_connection.dart';
import 'package:launcher_linux_ffi/fd_wait.dart';

/// Messages de l'isolate vers la session. L'arrêt de l'isolate, voulu ou non,
/// est annoncé par `null` (`onExit`).
typedef _Ready = ({bool ready});
typedef _Failure = ({String error});

class X11EventReader {
  X11EventReader._(this._stop, this._events);

  /// Démarre la lecture de [display] ; lève [X11Exception] si l'isolate ne
  /// peut pas s'y connecter.
  static Future<X11EventReader> start(String? display) async {
    final inbox = ReceivePort();
    final events = StreamController<X11Event>.broadcast();
    final ready = Completer<void>();
    final WakeSignal stop;
    try {
      stop = WakeSignal();
    } on FdException catch (e) {
      inbox.close();
      throw X11Exception('$e');
    }
    final reader = X11EventReader._(stop, events);

    void fail(String reason) {
      if (!ready.isCompleted) ready.completeError(X11Exception(reason));
    }

    inbox.listen((message) {
      switch (message) {
        // Les derniers événements peuvent arriver après close().
        case final X11Event event when !events.isClosed:
          events.add(event);
        case (ready: true):
          ready.complete();
        case (:final String error):
          fail(error);
        case null:
          inbox.close();
          reader._stopped = true;
          stop.close();
          fail('X11 event isolate stopped');
          unawaited(events.close());
      }
    });
    try {
      await Isolate.spawn(
        _main,
        (inbox.sendPort, display, stop.fd),
        onExit: inbox.sendPort,
        debugName: 'x11-events',
      );
    } catch (_) {
      inbox.close();
      stop.close();
      rethrow;
    }
    await ready.future;
    return reader;
  }

  final WakeSignal _stop;
  bool _stopped = false;
  final StreamController<X11Event> _events;

  Stream<X11Event> get events => _events.stream;

  /// L'isolate, endormi entre deux événements, est réveillé pour fermer sa
  /// connexion et s'arrêter.
  Future<void> close() async {
    if (!_stopped) _stop.signal();
    await _events.close();
  }
}

void _main((SendPort, String?, int) args) {
  final (out, display, stopFd) = args;
  final XConnection connection;
  try {
    connection = XConnection.open(display);
  } on X11Exception catch (e) {
    final _Failure failure = (error: e.message);
    out.send(failure);
    return;
  }
  final poller = FdPoller();
  const _Ready ready = (ready: true);
  out.send(ready);

  try {
    _watchExistingWindows(connection);
    while (true) {
      // Xlib lit parfois des événements en avance (pendant une requête) : ils
      // ne rendraient plus la connexion lisible.
      _forwardEvents(connection, out);
      final woken = poller.wait([connection.fd, stopFd]).readable;
      if (woken.contains(stopFd)) return;
    }
  } finally {
    poller.dispose();
    connection.close();
  }
}

void _watchExistingWindows(XConnection connection) {
  connection.selectEvents(
    connection.root,
    substructureNotifyMask | propertyChangeMask,
  );
  try {
    for (final child in connection.children()) {
      connection.selectEvents(child, propertyChangeMask);
    }
  } on X11Exception {
    // Fenêtre disparue entre-temps : les événements suivants rattraperont.
  }
}

void _forwardEvents(XConnection connection, SendPort out) {
  connection.drainEvents((type, window, atom) {
    switch (type) {
      case createNotify:
        connection.selectEvents(window, propertyChangeMask);
        out.send(X11Event(X11EventKind.windowCreated, window));
      case destroyNotify:
        out.send(X11Event(X11EventKind.windowDestroyed, window));
      case propertyNotify:
        out.send(
          X11Event(
            X11EventKind.propertyChanged,
            window,
            property: connection.atomName(atom),
          ),
        );
    }
  });
}
