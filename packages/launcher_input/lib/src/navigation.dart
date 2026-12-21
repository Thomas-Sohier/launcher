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
  /// (appui court : veille, appui long : menu Alimentation) ; jamais une
  /// touche de navigation.
  power,
}

/// Événement de navigation normalisé pour l'UI et le Shell.
class NavEvent {
  const NavEvent(this.key, this.pressed);
  final NavKey key;
  final bool pressed;
  bool get isDown => pressed;

  @override
  String toString() => 'NavEvent(${key.name}, down:$pressed)';
}
