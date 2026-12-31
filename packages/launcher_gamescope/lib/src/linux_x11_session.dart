// Implémentation de [X11Session] sur libX11 (Linux 64 bits).
//
// Une seule connexion X par serveur, ouverte et utilisée exclusivement dans un
// isolate worker dédié (événements et requêtes). La bibliothèque n'est chargée
// qu'à l'appel de [LinuxX11Session.open].

import 'package:launcher_gamescope/src/x11_session.dart';
import 'package:launcher_gamescope/src/x11_worker.dart';

/// Session X11 réelle. Les opérations s'exécutent dans un worker isolate afin
/// de ne jamais bloquer l'isolate UI Flutter.
class LinuxX11Session implements X11Session {
  LinuxX11Session._(this._worker, {required bool watchEvents})
      : _watchEvents = watchEvents;

  /// Ouvre [display] (ex. `:1`, `$DISPLAY` par défaut). Lève [X11Exception]
  /// hors Linux, sans libX11 ou sans serveur joignable.
  ///
  /// Sans [watchEvents], [events] reste vide et aucun événement n'est écouté :
  /// à préférer pour qui ne fait que lire et écrire des propriétés.
  ///
  /// [requestTimeout] borne l'attente de chaque requête vers le worker.
  static Future<LinuxX11Session> open({
    String? display,
    bool watchEvents = true,
    Duration requestTimeout = const Duration(seconds: 5),
  }) async {
    final worker = await X11Worker.start(
      display,
      watchEvents: watchEvents,
      requestTimeout: requestTimeout,
    );
    return LinuxX11Session._(worker, watchEvents: watchEvents);
  }

  final X11Worker _worker;
  final bool _watchEvents;

  @override
  int get rootWindow => _worker.rootWindow;

  @override
  Stream<X11Event> get events =>
      _watchEvents ? _worker.events : const Stream.empty();

  @override
  Future<List<X11Window>> listWindows() => _worker.listWindows();

  @override
  Future<List<int>?> readCardinals(int window, String property) =>
      _worker.readCardinals(window, property);

  @override
  Future<void> writeCardinals(
    int window,
    String property,
    List<int> values,
  ) =>
      _worker.writeCardinals(window, property, values);

  @override
  Future<bool> supportsKeyInjection() => _worker.supportsKeyInjection();

  @override
  Future<void> sendKeysym(int keysym) => _worker.sendKeysym(keysym);

  @override
  Future<void> close() => _worker.close();
}
