// Contract for injecting keyboard events into the currently running external
// application (used by the in-game overlay virtual keyboard).

enum SpecialKey { backspace, enter, space, left, right, escape, tab }

class KeyInjectionException implements Exception {
  const KeyInjectionException(this.message);

  final String message;

  @override
  String toString() => 'KeyInjectionException: $message';
}

abstract interface class KeyInjectorPort {
  Future<bool> isAvailable();

  Future<void> typeCharacter(String character);

  Future<void> pressKey(SpecialKey key);

  Future<void> close();
}

/// No-op injector for platforms or sessions without X11/XTest key injection.
class UnavailableKeyInjector implements KeyInjectorPort {
  const UnavailableKeyInjector();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<void> typeCharacter(String character) async {}

  @override
  Future<void> pressKey(SpecialKey key) async {}

  @override
  Future<void> close() async {}
}
