/// Échec d'une opération X11 (connexion, propriété, requête).
class X11Exception implements Exception {
  const X11Exception(this.message);

  final String message;

  @override
  String toString() => 'X11Exception: $message';
}

/// Fenêtre de premier niveau vue par la session.
class X11Window {
  const X11Window({required this.id, this.pid});

  final int id;

  /// `_NET_WM_PID`, null tant que le client ne l'a pas posé.
  final int? pid;
}

enum X11EventKind { windowCreated, windowDestroyed, propertyChanged }

/// Événement de la racine ou d'une fenêtre fille. [property] n'est renseigné
/// que pour [X11EventKind.propertyChanged].
class X11Event {
  const X11Event(this.kind, this.window, {this.property});

  final X11EventKind kind;
  final int window;
  final String? property;
}

/// Accès minimal à un serveur X11 : propriétés CARDINAL (format 32), liste
/// des fenêtres et événements. Les erreurs lèvent [X11Exception].
abstract interface class X11Session {
  /// Identifiant de la fenêtre racine.
  int get rootWindow;

  /// Fenêtres de premier niveau (enfants de la racine) avec leur PID.
  Future<List<X11Window>> listWindows();

  /// Valeurs CARDINAL d'une propriété de [window], null si absente.
  Future<List<int>?> readCardinals(int window, String property);

  /// Remplace la propriété CARDINAL [property] de [window].
  Future<void> writeCardinals(int window, String property, List<int> values);

  /// Indique si l'injection clavier synthétique (XTest) est disponible.
  Future<bool> supportsKeyInjection();

  /// Injecte un appui puis un relâchement de touche pour [keysym] via XTest.
  Future<void> sendKeysym(int keysym);

  /// Création/destruction de fenêtres et changements de propriétés.
  Stream<X11Event> get events;

  Future<void> close();
}
