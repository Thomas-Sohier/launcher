// What is drawn on the virtual keyboard: the keys of each layer, row by row.
// Pure data. Every row is [KeyboardLayout.columns] units wide so that the grid
// stays aligned.

import 'package:flutter/foundation.dart';

/// Which letters the alphabetic layer lays out.
enum KeyboardAlphabet { azerty, qwerty }

/// The page of keys on screen.
enum KeyboardLayer { letters, symbols }

/// Off, the next letter only, or until pressed again.
enum ShiftState { off, once, locked }

enum VirtualKeyKind {
  char,
  shift,

  /// Toggles between the letters and the symbols layers.
  layer,
  space,
  backspace,
  caretLeft,
  caretRight,
  ok,
}

@immutable
class VirtualKey {
  const VirtualKey(this.kind, {this.value = '', this.width = 1});

  const VirtualKey.char(String value, {int width = 1})
    : this(VirtualKeyKind.char, value: value, width: width);

  final VirtualKeyKind kind;

  /// The text a [VirtualKeyKind.char] key inserts; empty otherwise.
  final String value;

  /// Width in grid units.
  final int width;

  @override
  bool operator ==(Object other) =>
      other is VirtualKey &&
      other.kind == kind &&
      other.value == value &&
      other.width == width;

  @override
  int get hashCode => Object.hash(kind, value, width);

  @override
  String toString() => kind == VirtualKeyKind.char ? value : kind.name;
}

abstract final class KeyboardLayout {
  static const columns = 13;

  static const _digits = [
    '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', //
  ];

  static List<VirtualKey> _chars(List<String> values) => [
    for (final value in values) VirtualKey.char(value),
  ];

  static List<VirtualKey> get _digitRow => [
    ..._chars(_digits),
    const VirtualKey(VirtualKeyKind.backspace, width: 3),
  ];

  static List<VirtualKey> _bottomRow() => const [
    VirtualKey(VirtualKeyKind.layer, width: 2),
    VirtualKey(VirtualKeyKind.caretLeft),
    VirtualKey(VirtualKeyKind.space, width: 6),
    VirtualKey(VirtualKeyKind.caretRight),
    VirtualKey(VirtualKeyKind.ok, width: 3),
  ];

  static List<List<VirtualKey>> _letters(
    KeyboardAlphabet alphabet,
    bool shifted,
  ) {
    final (top, middle, bottom) = switch (alphabet) {
      KeyboardAlphabet.azerty => (
        'a z e r t y u i o p - _ /',
        'q s d f g h j k l m . : \'',
        'w x c v b n , ; ? ! @',
      ),
      KeyboardAlphabet.qwerty => (
        'q w e r t y u i o p - _ /',
        'a s d f g h j k l . ; : \'',
        'z x c v b n m , ? ! @',
      ),
    };
    List<VirtualKey> row(String keys) => _chars([
      for (final key in keys.split(' '))
        if (shifted) key.toUpperCase() else key,
    ]);
    return [
      _digitRow,
      row(top),
      row(middle),
      [const VirtualKey(VirtualKeyKind.shift, width: 2), ...row(bottom)],
      row('é è ê à â ç ù û î ï ô ë œ'),
      _bottomRow(),
    ];
  }

  static List<List<VirtualKey>> _symbols() => [
    _digitRow,
    _chars(r'/ \ - _ . , : ; = + '.trim().split(' ') + ["'", '"', '`']),
    _chars(r'( ) [ ] { } < > | & $ % #'.split(' ')),
    _chars('@ ! ? * ~ ^ € £ ° § « » …'.split(' ')),
    // Whole bits of a command line, typed in one press.
    const [
      VirtualKey.char('--', width: 2),
      VirtualKey.char('./', width: 2),
      VirtualKey.char('~/', width: 2),
      VirtualKey.char('&&', width: 2),
      VirtualKey.char(r'$HOME', width: 3),
      VirtualKey.char('.sh', width: 2),
    ],
    _bottomRow(),
  ];

  /// The rows of [layer]; [shifted] only applies to the letters.
  static List<List<VirtualKey>> rows(
    KeyboardAlphabet alphabet,
    KeyboardLayer layer, {
    bool shifted = false,
  }) => switch (layer) {
    KeyboardLayer.letters => _letters(alphabet, shifted),
    KeyboardLayer.symbols => _symbols(),
  };
}
