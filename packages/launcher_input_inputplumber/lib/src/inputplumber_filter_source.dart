/// Filtre d'événements d'InputPlumber, par source (`hidraw://hidraw1`…).
/// Frontière D-Bus injectée : aucun type `dbus` ne la traverse. Les échecs
/// arrivent en `InputPlumberException`.
abstract interface class InputPlumberFilterSource {
  /// Capacités que chaque source peut taire.
  Future<Map<String, List<String>>> filterableEvents();

  /// Capacités tues en ce moment ; une source sans filtre est absente.
  Future<Map<String, List<String>>> filteredEvents();

  /// Remplace **tout** le filtre. InputPlumber peut refuser sans le dire :
  /// relire [filteredEvents] après l'écriture.
  Future<void> setFilteredEvents(Map<String, List<String>> events);

  /// InputPlumber ou une de ses sources vient d'apparaître (démarrage du
  /// service, réveil) : une source revient avec son filtre d'origine.
  Stream<void> get resets;

  Future<void> close();
}
