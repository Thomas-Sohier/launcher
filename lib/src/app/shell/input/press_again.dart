// An action that takes a second press within a short time.

class PressAgain {
  static const Duration _window = Duration(seconds: 4);

  Duration? _armedAt;

  /// True when this press, at [now] on a monotonic clock, confirms the one
  /// before; otherwise it waits for the next.
  bool press(Duration now) {
    final armedAt = _armedAt;
    if (armedAt != null && now - armedAt < _window) {
      _armedAt = null;
      return true;
    }
    _armedAt = now;
    return false;
  }

  /// Forgets the first press: the focus left what it armed.
  void disarm() => _armedAt = null;
}
