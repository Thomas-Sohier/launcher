// Implémentation Linux X11/XTest de [KeyInjectorPort].
//
// Traduit les caractères Unicode et les touches spéciales en keysyms X11 et
// les achemine vers le serveur X11 de l'application en cours (typiquement via
// [GamescopeCompositor.sendKeysym]).

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/text_entry/application/key_injector_port.dart';
import 'package:switch_launcher/src/gamescope/gamescope_compositor.dart';

/// Convertit un caractère unique en keysym X11, ou null s'il n'est pas
/// représentable (chaîne vide, plusieurs points de code ou caractère de
/// contrôle).
///
/// Les plages ASCII imprimable (`0x0020..0x007E`) et Latin-1 (`0x00A0..0x00FF`)
/// correspondent 1:1 à leur keysym X11 ; les points de code `>= 0x0100`
/// utilisent la convention Unicode X11 `0x01000000 | codePoint`.
@visibleForTesting
int? keysymForCharacter(String character) {
  final runes = character.runes;
  if (runes.length != 1) return null;
  final rune = runes.first;
  if ((rune >= 0x0020 && rune <= 0x007E) ||
      (rune >= 0x00A0 && rune <= 0x00FF)) {
    return rune;
  }
  if (rune >= 0x0100 && rune <= 0x10FFFF) {
    return 0x01000000 | rune;
  }
  return null;
}

/// Convertit une [SpecialKey] en son keysym X11 standard.
@visibleForTesting
int keysymForSpecialKey(SpecialKey key) => switch (key) {
  SpecialKey.backspace => 0xff08, // XK_BackSpace
  SpecialKey.enter => 0xff0d, // XK_Return
  SpecialKey.space => 0x0020, // XK_space
  SpecialKey.left => 0xff51, // XK_Left
  SpecialKey.right => 0xff53, // XK_Right
  SpecialKey.escape => 0xff1b, // XK_Escape
  SpecialKey.tab => 0xff09, // XK_Tab
};

/// Injecteur de frappes X11/XTest.
///
/// Accepte soit une fonction directe [sendKeysym], soit un résolveur
/// [resolveCompositor] renvoyant le [GamescopeCompositor] actif (null hors
/// session gamescope).
class LinuxX11KeyInjector implements KeyInjectorPort {
  LinuxX11KeyInjector({
    Future<void> Function(int keysym)? sendKeysym,
    GamescopeCompositor? Function()? resolveCompositor,
  }) : assert(
         sendKeysym == null || resolveCompositor == null,
         'Pass either sendKeysym or resolveCompositor, not both.',
       ),
       _sendKeysym = sendKeysym,
       _resolveCompositor = resolveCompositor;

  final Future<void> Function(int keysym)? _sendKeysym;
  final GamescopeCompositor? Function()? _resolveCompositor;
  bool _closed = false;

  Future<void> Function(int keysym)? _resolveSender() {
    if (_closed) return null;
    if (_sendKeysym case final send?) return send;
    final compositor = _resolveCompositor?.call();
    return compositor?.sendKeysym;
  }

  @override
  Future<bool> isAvailable() async {
    if (_closed) return false;
    if (_sendKeysym != null) return true;
    final compositor = _resolveCompositor?.call();
    if (compositor == null) return false;
    return compositor.supportsKeyInjection();
  }

  @override
  Future<void> typeCharacter(String character) async {
    final send = _resolveSender();
    if (send == null) {
      throw const KeyInjectionException('X11 key injection is unavailable');
    }
    final keysym = keysymForCharacter(character);
    if (keysym == null) {
      throw KeyInjectionException('Unsupported character: "$character"');
    }
    await _dispatch(send, keysym);
  }

  @override
  Future<void> pressKey(SpecialKey key) async {
    final send = _resolveSender();
    if (send == null) {
      throw const KeyInjectionException('X11 key injection is unavailable');
    }
    await _dispatch(send, keysymForSpecialKey(key));
  }

  Future<void> _dispatch(
    Future<void> Function(int keysym) send,
    int keysym,
  ) async {
    try {
      await send(keysym);
    } catch (e) {
      if (e is KeyInjectionException) rethrow;
      throw KeyInjectionException('$e');
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
  }
}
