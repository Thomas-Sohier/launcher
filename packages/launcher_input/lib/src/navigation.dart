enum NavKey {
  up,
  down,
  left,
  right,
  a,
  b,
  x,
  y,
  l,
  r,
  l2,
  r2,
  plus,
  minus,

  /// Menu rapide (bouton Legion droit sur Legion Go). Les backends qui ne
  /// savent pas l'émettre (evdev) ne le produisent jamais ; le clavier le
  /// mappe sur F1.
  quickMenu,

  /// Touches de volume de la machine (bascule latérale de la Legion Go).
  /// Traitées par le shell quel que soit l'écran, même pendant un jeu.
  volumeUp,
  volumeDown,

  /// Bouton d'alimentation de la machine, lu sans grab. Le shell s'en sert
  /// pour la mise en veille ; jamais une touche de navigation.
  power,

  /// Bouton Capture d'écran (`QuickAccess2` / `ui_screenshot`).
  /// Traité par le shell quel que soit l'écran, même pendant un jeu.
  screenshot,
}

/// Événement de navigation normalisé pour l'UI et le Shell.
class NavEvent {
  const NavEvent(this.key, {required this.pressed});
  final NavKey key;
  final bool pressed;
  bool get isDown => pressed;

  @override
  String toString() => 'NavEvent(${key.name}, down:$pressed)';
}
