// Worker X11 sur un isolate dédié : une seule connexion Xlib par serveur,
// partagée entre les événements et les requêtes (listWindows, readCardinals,
// writeCardinals). Aucun appel FFI Xlib bloquant ne s'exécute sur l'isolate UI.

import 'dart:async';
import 'dart:collection';
import 'dart:isolate';

import 'package:launcher_gamescope/src/x11_session.dart';
import 'package:launcher_gamescope/src/x_connection.dart';
import 'package:launcher_linux_ffi/fd_wait.dart';

/// Ouvre une connexion X11 dans le worker. Doit être une fonction de haut
/// niveau ou statique pour être transmissible à [Isolate.spawn].
typedef X11ConnectionOpener = X11WorkerConnection Function(String? display);

/// Commandes envoyées de l'isolate principal vers le worker.
sealed class _WorkerCommand {
  const _WorkerCommand();
}

final class _ListWindowsCommand extends _WorkerCommand {
  const _ListWindowsCommand(this.id);
  final int id;
}

final class _ReadCardinalsCommand extends _WorkerCommand {
  const _ReadCardinalsCommand(this.id, this.window, this.property);
  final int id;
  final int window;
  final String property;
}

final class _WriteCardinalsCommand extends _WorkerCommand {
  const _WriteCardinalsCommand(
      this.id, this.window, this.property, this.values);
  final int id;
  final int window;
  final String property;
  final List<int> values;
}

final class _SupportsKeyInjectionCommand extends _WorkerCommand {
  const _SupportsKeyInjectionCommand(this.id);
  final int id;
}

final class _SendKeysymCommand extends _WorkerCommand {
  const _SendKeysymCommand(this.id, this.keysym);
  final int id;
  final int keysym;
}

final class _StopCommand extends _WorkerCommand {
  const _StopCommand();
}

/// Messages du worker vers l'isolate principal. L'arrêt de l'isolate, voulu ou
/// non, est annoncé par `null` (`onExit`).
typedef _Ready = ({int rootWindow, SendPort commandPort});
typedef _Failure = ({String error});
typedef _Reply = ({int id, Object? value, String? error});

class X11Worker {
  X11Worker._(
    this._inbox,
    this._wake,
    this._events,
    this._exited, {
    required this.requestTimeout,
  });

  /// Démarre le worker sur [display] ; lève [X11Exception] si le réveil natif
  /// ou la connexion X11 échoue.
  static Future<X11Worker> start(
    String? display, {
    bool watchEvents = true,
    Duration requestTimeout = const Duration(seconds: 5),
    X11ConnectionOpener openConnection = XConnection.open,
  }) async {
    final inbox = ReceivePort();
    final events = StreamController<X11Event>.broadcast();
    final ready = Completer<int>();
    final exited = Completer<void>();
    final WakeSignal wake;
    try {
      wake = WakeSignal();
    } on FdException catch (e) {
      inbox.close();
      await events.close();
      throw X11Exception('$e');
    } on UnsupportedError catch (e) {
      inbox.close();
      await events.close();
      throw X11Exception('$e');
    }
    final worker = X11Worker._(
      inbox,
      wake,
      events,
      exited,
      requestTimeout: requestTimeout,
    );

    void failStart(String reason) {
      if (!ready.isCompleted) ready.completeError(X11Exception(reason));
    }

    inbox.listen((message) {
      switch (message) {
        // Les derniers événements peuvent arriver après close().
        case final X11Event event when !events.isClosed:
          events.add(event);
        case (rootWindow: final int root, commandPort: final SendPort port):
          worker._commandPort = port;
          if (worker._closed) {
            // close() a été appelé pendant le démarrage.
            port.send(const _StopCommand());
            worker._wake.signal();
          }
          if (!ready.isCompleted) ready.complete(root);
        case (error: final String error):
          failStart(error);
        case (:final int id, :final Object? value, :final String? error):
          worker._completeRequest(id, value, error);
        case null:
          failStart('X11 worker isolate stopped');
          worker._onExit();
      }
    });

    try {
      await Isolate.spawn(
        _main,
        (inbox.sendPort, display, wake.fd, watchEvents, openConnection),
        onExit: inbox.sendPort,
        debugName: 'x11-worker',
      );
    } catch (_) {
      inbox.close();
      wake.close();
      await events.close();
      rethrow;
    }

    try {
      worker._rootWindow = await ready.future;
      return worker;
    } catch (_) {
      worker._closed = true;
      await exited.future;
      await events.close();
      rethrow;
    }
  }

  final ReceivePort _inbox;
  final WakeSignal _wake;
  final StreamController<X11Event> _events;
  final Completer<void> _exited;
  final Duration requestTimeout;
  final Map<int, Completer<Object?>> _pending = {};

  SendPort? _commandPort;
  late final int _rootWindow;
  int _nextId = 1;
  bool _closed = false;
  bool _stopped = false;

  int get rootWindow => _rootWindow;

  Stream<X11Event> get events => _events.stream;

  Future<List<X11Window>> listWindows() =>
      _request<List<X11Window>>(_ListWindowsCommand.new);

  Future<List<int>?> readCardinals(int window, String property) =>
      _request<List<int>?>(
        (id) => _ReadCardinalsCommand(id, window, property),
      );

  Future<void> writeCardinals(
    int window,
    String property,
    List<int> values,
  ) =>
      _request<void>(
        (id) => _WriteCardinalsCommand(id, window, property, List.of(values)),
      );

  Future<bool> supportsKeyInjection() =>
      _request<bool>(_SupportsKeyInjectionCommand.new);

  Future<void> sendKeysym(int keysym) =>
      _request<void>((id) => _SendKeysymCommand(id, keysym));

  Future<T> _request<T>(_WorkerCommand Function(int id) build) {
    final port = _commandPort;
    if (_closed || _stopped || port == null) {
      return Future.error(const X11Exception('X11 connection is closed'));
    }
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;

    final timer = Timer(requestTimeout, () {
      final pending = _pending.remove(id);
      if (pending != null && !pending.isCompleted) {
        pending.completeError(const X11Exception('X11 request timed out'));
      }
    });

    port.send(build(id));
    _wake.signal();

    return completer.future
        .whenComplete(timer.cancel)
        .then((value) => value as T);
  }

  void _completeRequest(int id, Object? value, String? error) {
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;
    if (error != null) {
      completer.completeError(X11Exception(error));
    } else {
      completer.complete(value);
    }
  }

  void _failPending(X11Exception error) {
    if (_pending.isEmpty) return;
    final pending = List.of(_pending.values);
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
  }

  void _onExit() {
    final wasClosed = _closed;
    _closed = true;
    _stopped = true;
    _inbox.close();
    _wake.close();
    _failPending(
      X11Exception(
        wasClosed ? 'X11 connection is closed' : 'X11 worker isolate stopped',
      ),
    );
    unawaited(_events.close());
    if (!_exited.isCompleted) _exited.complete();
  }

  /// Demande l'arrêt du worker, échoue les requêtes en cours et attend la
  /// fermeture complète de l'isolate et de la connexion X.
  Future<void> close() async {
    if (!_closed) {
      _closed = true;
      _failPending(const X11Exception('X11 connection is closed'));
      final port = _commandPort;
      if (!_stopped && port != null) {
        port.send(const _StopCommand());
        _wake.signal();
      } else if (!_stopped) {
        _wake.signal();
      }
    }
    await _exited.future;
    await _events.close();
  }
}

Future<void> _main(
  (SendPort, String?, int, bool, X11ConnectionOpener) args,
) async {
  final (out, display, wakeFd, watchEvents, openConnection) = args;
  final X11WorkerConnection connection;
  try {
    connection = openConnection(display);
  } on X11Exception catch (e) {
    final _Failure failure = (error: e.message);
    out.send(failure);
    return;
  }

  final poller = FdPoller();
  final wake = WakeSignal.attach(wakeFd);
  final commandInbox = ReceivePort();
  final pendingCommands = Queue<_WorkerCommand>();
  var stopRequested = false;
  var receivedCommands = 0;
  var drainedSignals = 0;
  Completer<void>? commandArrived;

  final subscription = commandInbox.listen((message) {
    if (message is _WorkerCommand) {
      receivedCommands++;
      if (message is _StopCommand) {
        stopRequested = true;
      } else {
        pendingCommands.add(message);
      }
      final waiting = commandArrived;
      commandArrived = null;
      if (waiting != null && !waiting.isCompleted) waiting.complete();
    }
  });

  try {
    if (watchEvents) {
      _watchExistingWindows(connection);
    }
    final _Ready ready = (
      rootWindow: connection.root,
      commandPort: commandInbox.sendPort,
    );
    out.send(ready);

    while (!stopRequested) {
      if (watchEvents) {
        _forwardEvents(connection, out);
      }

      while (pendingCommands.isNotEmpty) {
        final command = pendingCommands.removeFirst();
        _handleCommand(connection, command, out);
        // Xlib lit parfois des événements en avance pendant une requête
        // synchrone : ils ne rendraient plus la connexion lisible.
        if (watchEvents) {
          _forwardEvents(connection, out);
        }
        if (stopRequested) break;
      }

      if (stopRequested) break;

      // Chaque send() étant suivi d'un wake.signal(), si l'eventfd compte
      // plus de signaux que de messages déjà reçus sur commandInbox, les
      // commandes manquantes sont déjà en transit : attendre leur livraison
      // avant de retourner dormir dans poll().
      if (receivedCommands < drainedSignals) {
        final waiting = commandArrived ??= Completer<void>();
        await waiting.future;
        continue;
      }

      final woken = poller.wait([connection.fd, wakeFd]);
      if (woken.failed.contains(connection.fd) ||
          woken.failed.contains(wakeFd)) {
        return;
      }
      if (woken.readable.contains(wakeFd)) {
        drainedSignals += wake.drain();
      }
      if (!watchEvents && woken.readable.contains(connection.fd)) {
        // Évite une boucle active si le serveur envoie un événement non
        // sollicité (ex. MappingNotify) alors que watchEvents est false.
        connection.drainEvents(_discardEvent);
      }
    }
  } on X11Exception catch (e) {
    final _Failure failure = (error: e.message);
    out.send(failure);
  } finally {
    await subscription.cancel();
    commandInbox.close();
    poller.dispose();
    connection.close();
  }
}

void _discardEvent(int type, int window, int atom) {}

void _handleCommand(
  X11WorkerConnection connection,
  _WorkerCommand command,
  SendPort out,
) {
  switch (command) {
    case _ListWindowsCommand(:final id):
      _reply(out, id, () => _listWindows(connection));
    case _ReadCardinalsCommand(:final id, :final window, :final property):
      _reply(out, id, () {
        final values = connection.readCardinals(window, property);
        if (values != null && values.isNotEmpty) return values;
        if (property == '_NET_WM_PID') {
          final pid = connection.clientPid(window);
          if (pid != null) return [pid];
        }
        return values;
      });
    case _WriteCardinalsCommand(
        :final id,
        :final window,
        :final property,
        :final values,
      ):
      _reply(out, id, () {
        connection.writeCardinals(window, property, values);
        return null;
      });
    case _SupportsKeyInjectionCommand(:final id):
      _reply(out, id, () => connection.supportsKeyInjection);
    case _SendKeysymCommand(:final id, :final keysym):
      _reply(out, id, () {
        connection.sendKeysym(keysym);
        return null;
      });
    case _StopCommand():
      break;
  }
}

void _reply(SendPort out, int id, Object? Function() action) {
  try {
    final _Reply reply = (id: id, value: action(), error: null);
    out.send(reply);
  } on X11Exception catch (e) {
    final _Reply reply = (id: id, value: null, error: e.message);
    out.send(reply);
  }
}

List<X11Window> _listWindows(X11WorkerConnection connection) => [
      for (final id in connection.children())
        X11Window(id: id, pid: _pidOf(connection, id)),
    ];

/// Null aussi pour une fenêtre détruite depuis l'énumération : elle ne doit
/// pas faire échouer la liste des autres.
int? _pidOf(X11WorkerConnection connection, int window) {
  try {
    return connection.readCardinals(window, '_NET_WM_PID')?.firstOrNull ??
        connection.clientPid(window);
  } on X11Exception {
    return null;
  }
}

void _watchExistingWindows(X11WorkerConnection connection) {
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

void _forwardEvents(X11WorkerConnection connection, SendPort out) {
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
