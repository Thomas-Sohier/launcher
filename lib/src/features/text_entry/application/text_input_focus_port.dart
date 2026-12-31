// Contract for observing text-field focus changes in external applications
// (used to auto-open/close the overlay virtual keyboard under Gamescope).

abstract interface class TextInputFocusPort {
  Stream<bool> get focusChanges;

  Future<void> close();
}

/// No-op focus monitor for platforms or sessions without IBus panel support.
class UnavailableTextInputFocus implements TextInputFocusPort {
  const UnavailableTextInputFocus();

  @override
  Stream<bool> get focusChanges => const Stream.empty();

  @override
  Future<void> close() async {}
}
