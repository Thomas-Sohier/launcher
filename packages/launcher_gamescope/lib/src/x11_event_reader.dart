// Lecture des événements X sur un isolate dédié, avec sa propre connexion.

import 'dart:async';
import 'dart:isolate';

import 'x11_session.dart';
import 'x_connection.dart';

/// Messages de l'isolate vers la session. L'arrêt de l'isolate, voulu ou non,
/// est annoncé par `null` (`onExit`).
typedef _Ready = ({SendPort commands});
typedef _Failure = ({String error});

const String _cmdStop = 'stop';

class X11EventReader {
  X11EventReader._(SendPort commands, this._events) : _commands = commands;

  /// Démarre la lecture de [display] ; lève [X11Exception] si l'isolate ne
  /// peut pas s'y connecter.
  static Future<X11EventReader> start(String? display) async {
    final inbox = ReceivePort();
    final events = StreamController<X11Event>.broadcast();
    final ready = Completer<SendPort>();

    void fail(String reason) {
      if (!ready.isCompleted) ready.completeError(X11Exception(reason));
    }

    inbox.listen((message) {
      switch (message) {
        // Les derniers événements peuvent arriver après close().
        case final X11Event event when !events.isClosed:
          events.add(event);
        case (:final SendPort commands):
          ready.complete(commands);
        case (:final String error):
          fail(error);
        case null:
          inbox.close();
          fail('X11 event isolate stopped');
          unawaited(events.close());
      }
    });
    try {
      await Isolate.spawn(
        _main,
        (inbox.sendPort, display),
        onExit: inbox.sendPort,
      );
    } catch (_) {
      inbox.close();
      rethrow;
    }
    return X11EventReader._(await ready.future, events);
  }

  final SendPort _commands;
  final StreamController<X11Event> _events;

  Stream<X11Event> get events => _events.stream;

  /// L'isolate ferme sa connexion et s'arrête à son prochain tour.
  Future<void> close() async {
    _commands.send(_cmdStop);
    await _events.close();
  }
}

Future<void> _main((SendPort, String?) args) async {
  final (out, display) = args;
  final XConnection connection;
  try {
    connection = XConnection.open(display);
  } on X11Exception catch (e) {
    final _Failure failure = (error: e.message);
    out.send(failure);
    return;
  }
  var stopped = false;
  final commands = ReceivePort()..listen((_) => stopped = true);
  final _Ready ready = (commands: commands.sendPort);
  out.send(ready);

  try {
    _watchExistingWindows(connection);
    while (!stopped) {
      if (connection.waitForEvents(100)) _forwardEvents(connection, out);
      // Rend la main pour traiter la commande d'arrêt.
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  } finally {
    connection.close();
    commands.close();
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
