/// Un signal `org.shadowblip.Input.DBusDevice.InputEvent(s action, d value)`.
class InputPlumberEvent {
  const InputPlumberEvent(this.action, this.value);

  final String action;

  /// 1.0 pressé, 0.0 relâché (les gâchettes analogiques donnent une valeur
  /// intermédiaire).
  final double value;
}

/// Modes de `CompositeDevice.InterceptMode` (u).
abstract final class InterceptMode {
  /// Rien n'est intercepté : tout va au jeu.
  static const int none = 0;

  /// Les événements passent au jeu ; seules les activations déclarées par
  /// `SetInterceptActivation` basculent en interception.
  static const int pass = 1;

  /// Tout est intercepté et sort par le signal D-Bus, rien n'atteint le jeu.
  static const int always = 2;

  /// Seules les manettes sont interceptées.
  static const int gamepadOnly = 3;
}

/// Ce qui arrive au service ou à la manette composite.
enum InputPlumberLink {
  /// Le service ou la manette composite a disparu.
  lost,

  /// Il est de retour (ou vient de redémarrer) avec ses réglages d'origine.
  returned,

  /// La manette a changé : ne compte que si elle était perdue.
  changed,
}

/// Une activation d'interception : boutons qui la déclenchent, événement
/// émis vers la cible D-Bus.
class InterceptActivation {
  const InterceptActivation(this.buttons, this.target);

  final List<String> buttons;
  final String target;
}

/// Frontière D-Bus injectée : aucun type `dbus` ne la traverse.
abstract interface class InputPlumberSource {
  /// Nom du périphérique composite ("Lenovo Legion Go"), null si illisible.
  Future<String?> deviceName();

  Future<int> readInterceptMode();
  Future<void> setInterceptMode(int mode);
  Future<void> setInterceptActivation(InterceptActivation activation);

  /// `SetTargetDevices` : types des périphériques virtuels (`xb360`,
  /// `keyboard`, `mouse`…) que voient les applications.
  Future<void> setTargetDevices(List<String> types);

  /// Types des périphériques virtuels en place, null si illisibles.
  Future<List<String>?> readTargetDevices();

  /// Chemin du profil actif (`ProfilePath`), null si illisible ou vide.
  Future<String?> readProfilePath();

  /// YAML du profil actif (`GetProfileYaml()`), null si illisible ou vide.
  Future<String?> readProfileYaml();

  /// Charge un profil depuis une chaîne YAML (`LoadProfileFromYaml(s)`).
  Future<void> loadProfileFromYaml(String yaml);

  /// Charge un profil depuis un chemin de fichier (`LoadProfilePath(s)`).
  Future<void> loadProfilePath(String path);

  /// Signaux `InputEvent` de la cible D-Bus.
  Stream<InputPlumberEvent> get events;

  /// Perte et retour du service ou de la manette composite.
  Stream<InputPlumberLink> get link;

  /// Relit les chemins de la manette et de la cible, qui ont pu changer, et
  /// réabonne [events].
  Future<void> refresh();

  Future<void> close();
}

/// L'appel D-Bus a échoué (service parti, refus polkit…).
class InputPlumberException implements Exception {
  const InputPlumberException(this.message);

  final String message;

  @override
  String toString() => message;
}
