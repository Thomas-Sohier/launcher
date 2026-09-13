enum NavKey { up, down, left, right, a, b, x, y, l, r, plus, minus }

/// Événement de navigation normalisé pour l'UI et le Shell.
class NavEvent {
  const NavEvent(this.key, this.pressed);
  final NavKey key;
  final bool pressed;
  bool get isDown => pressed;

  @override
  String toString() => 'NavEvent(${key.name}, down:$pressed)';
}
