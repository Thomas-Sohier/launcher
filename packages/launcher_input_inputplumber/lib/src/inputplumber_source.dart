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

  /// Signaux `InputEvent` de la cible D-Bus.
  Stream<InputPlumberEvent> get events;

  Future<void> close();
}

/// L'appel D-Bus a échoué (service parti, refus polkit…).
class InputPlumberException implements Exception {
  const InputPlumberException(this.message);

  final String message;

  @override
  String toString() => message;
}
