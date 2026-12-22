// Implémentation de [X11Session] sur libX11 (Linux 64 bits).
//
// Deux connexions X distinctes : celle de l'isolate courant sert aux
// requêtes (propriétés, liste des fenêtres), celle d'un isolate dédié lit les
// événements. La bibliothèque n'est chargée qu'à l'appel de
// [LinuxX11Session.open].

import 'package:launcher_gamescope/src/x11_event_reader.dart';
import 'package:launcher_gamescope/src/x11_session.dart';
import 'package:launcher_gamescope/src/x_connection.dart';

/// Session X11 réelle. Les opérations sont synchrones côté Xlib ; l'API est
/// asynchrone pour rester interchangeable avec d'autres implémentations.
class LinuxX11Session implements X11Session {
  LinuxX11Session._(this._connection, this._reader);

  /// Ouvre [display] (ex. `:1`, `$DISPLAY` par défaut). Lève [X11Exception]
  /// hors Linux, sans libX11 ou sans serveur joignable.
  ///
  /// Sans [watchEvents], [events] reste vide et aucun isolate ne tourne : à
  /// préférer pour qui ne fait que lire et écrire des propriétés.
  static Future<LinuxX11Session> open({
    String? display,
    bool watchEvents = true,
  }) async {
    final connection = XConnection.open(display);
    try {
      return LinuxX11Session._(
        connection,
        watchEvents ? await X11EventReader.start(display) : null,
      );
    } catch (_) {
      connection.close();
      rethrow;
    }
  }

  final XConnection _connection;
  final X11EventReader? _reader;

  @override
  int get rootWindow => _connection.root;

  @override
  Stream<X11Event> get events => _reader?.events ?? const Stream.empty();

  @override
  Future<List<X11Window>> listWindows() async => [
        for (final id in _connection.children())
          X11Window(id: id, pid: _pidOf(id)),
      ];

  /// Null aussi pour une fenêtre détruite depuis l'énumération : elle ne doit
  /// pas faire échouer la liste des autres.
  int? _pidOf(int window) {
    try {
      return _connection.readCardinals(window, '_NET_WM_PID')?.firstOrNull;
    } on X11Exception {
      return null;
    }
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
    _connection.close();
    await _reader?.close();
  }
}
