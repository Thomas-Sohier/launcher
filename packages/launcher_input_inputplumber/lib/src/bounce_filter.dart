/// Écarte les rebonds d'un bouton : son contact se rouvre et se referme
/// pendant l'appui, et un clic en vaut plusieurs.
///
/// Mesuré le 22/12/2026 sur le bouton Legion droit : un rebond suit le
/// relâchement de 7 à 12 ms, un doigt rapide de 76 ms au moins.
class BounceFilter {
  BounceFilter([Duration Function()? elapsed])
      : _elapsed = elapsed ?? _monotonic();

  static const window = Duration(milliseconds: 30);

  final Duration Function() _elapsed;
  final _released = <Object, Duration>{};

  /// Boutons dont l'appui en cours est un rebond écarté.
  final _bouncing = <Object>{};

  static Duration Function() _monotonic() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  /// Vrai si cet événement de [button] fait partie d'un rebond. Le premier
  /// appui passe toujours, sans attente.
  bool rejects(Object button, {required bool pressed}) {
    final now = _elapsed();
    if (!pressed) {
      _released[button] = now;
      return _bouncing.remove(button);
    }
    final released = _released[button];
    if (released == null || now - released >= window) {
      _bouncing.remove(button);
      return false;
    }
    _bouncing.add(button);
    return true;
  }
}
