// State of the virtual keyboard: the text being typed, the caret in it, and the
// key under the cursor. Immutable and pure; an intent that changes nothing
// returns the same instance, which is how the caller tells a wall from a move.
//
// Positions in the text are counted in graphemes, so an accent or an emoji is
// one step of the caret and is deleted whole.

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:launcher_ui/src/keyboard/keyboard_layout.dart';

enum KeyDirection { up, down, left, right }

@immutable
class TextKeyboardModel {
  const TextKeyboardModel._({
    required this.text,
    required this.caret,
    required this.maxLength,
    required this.alphabet,
    required this.layer,
    required this.shift,
    required this.row,
    required this.column,
    required double anchor,
  }) : _anchor = anchor;

  /// Opens on [text], caret at its end, cursor on the first letter.
  factory TextKeyboardModel({
    String text = '',
    int? maxLength,
    KeyboardAlphabet alphabet = KeyboardAlphabet.qwerty,
  }) {
    var characters = _clean(text).characters;
    if (maxLength != null) characters = characters.take(maxLength);
    return TextKeyboardModel._(
      text: characters.string,
      caret: characters.length,
      maxLength: maxLength,
      alphabet: alphabet,
      layer: KeyboardLayer.letters,
      shift: ShiftState.off,
      row: 1,
      column: 0,
      anchor: .5,
    );
  }

  final String text;

  /// Graphemes before the caret.
  final int caret;
  final int? maxLength;
  final KeyboardAlphabet alphabet;
  final KeyboardLayer layer;
  final ShiftState shift;

  /// The key under the cursor.
  final int row;
  final int column;

  /// Horizontal position, in grid units, that vertical moves aim at: going
  /// down through a wide key and back returns to where it started.
  final double _anchor;

  int get length => text.characters.length;
  String get beforeCaret => text.characters.take(caret).string;
  bool get isEmpty => text.isEmpty;
  bool get isFull => maxLength != null && length >= maxLength!;

  List<List<VirtualKey>> get rows =>
      KeyboardLayout.rows(alphabet, layer, shifted: shift != ShiftState.off);

  VirtualKey get focusedKey => rows[row][column];

  // --- Cursor ---------------------------------------------------------------

  /// Left and right wrap within the row; up and down stop at the edges and
  /// land on the key nearest to where the cursor was.
  TextKeyboardModel move(KeyDirection direction) {
    final grid = rows;
    switch (direction) {
      case KeyDirection.left || KeyDirection.right:
        final step = direction == KeyDirection.left ? -1 : 1;
        final next = (column + step) % grid[row].length;
        return _with(column: next, anchor: _centre(grid[row], next));
      case KeyDirection.up || KeyDirection.down:
        final next = row + (direction == KeyDirection.up ? -1 : 1);
        if (next < 0 || next >= grid.length) return this;
        return _with(row: next, column: _nearest(grid[next], _anchor));
    }
  }

  /// Puts the cursor on a key (a tap).
  TextKeyboardModel focus(int row, int column) {
    final grid = rows;
    if (row < 0 || row >= grid.length) return this;
    if (column < 0 || column >= grid[row].length) return this;
    if (row == this.row && column == this.column) return this;
    return _with(row: row, column: column, anchor: _centre(grid[row], column));
  }

  static double _centre(List<VirtualKey> keys, int column) {
    var x = 0.0;
    for (var i = 0; i < column; i++) {
      x += keys[i].width;
    }
    return x + keys[column].width / 2;
  }

  /// The key covering [x], or the closest one.
  static int _nearest(List<VirtualKey> keys, double x) {
    var start = 0.0;
    for (var i = 0; i < keys.length; i++) {
      final end = start + keys[i].width;
      if (x < end) return i;
      start = end;
    }
    return keys.length - 1;
  }

  // --- Keys -----------------------------------------------------------------

  /// Presses the focused key. OK is the caller's: it returns this model.
  TextKeyboardModel press() => switch (focusedKey.kind) {
    VirtualKeyKind.char => _type(focusedKey.value),
    VirtualKeyKind.shift => cycleShift(),
    VirtualKeyKind.layer => toggleLayer(),
    VirtualKeyKind.space => space(),
    VirtualKeyKind.backspace => backspace(),
    VirtualKeyKind.caretLeft => moveCaret(-1),
    VirtualKeyKind.caretRight => moveCaret(1),
    VirtualKeyKind.ok => this,
  };

  /// A key of the grid: a one-off shift is spent on it.
  TextKeyboardModel _type(String value) {
    final typed = insert(value);
    return identical(typed, this) || shift != ShiftState.once
        ? typed
        : typed._with(shift: ShiftState.off);
  }

  /// Off, then the next letter, then locked, then off.
  TextKeyboardModel cycleShift() => _with(
    shift: ShiftState.values[(shift.index + 1) % ShiftState.values.length],
  );

  TextKeyboardModel toggleLayer() {
    final next = layer == KeyboardLayer.letters
        ? KeyboardLayer.symbols
        : KeyboardLayer.letters;
    final grid = KeyboardLayout.rows(alphabet, next);
    return _with(layer: next, column: _nearest(grid[row], _anchor));
  }

  // --- Text -----------------------------------------------------------------

  /// Inserts at the caret (a physical keyboard, or a key of the grid). Control
  /// characters are dropped and the text never grows past [maxLength].
  TextKeyboardModel insert(String value) {
    var added = _clean(value).characters;
    final limit = maxLength;
    if (limit != null) added = added.take((limit - length).clamp(0, limit));
    if (added.isEmpty) return this;
    final head = '$beforeCaret${added.string}';
    final tail = text.characters.skip(caret).string;
    // Counted again: a combining mark merges with the grapheme before it.
    return _with(text: '$head$tail', caret: head.characters.length);
  }

  TextKeyboardModel space() => insert(' ');

  /// Deletes the grapheme before the caret.
  TextKeyboardModel backspace() {
    if (caret == 0) return this;
    final head = text.characters.take(caret - 1).string;
    final tail = text.characters.skip(caret).string;
    return _with(text: '$head$tail', caret: caret - 1);
  }

  /// Deletes the grapheme after the caret.
  TextKeyboardModel deleteForward() {
    if (caret >= length) return this;
    final tail = text.characters.skip(caret + 1).string;
    return _with(text: '$beforeCaret$tail');
  }

  TextKeyboardModel moveCaret(int delta) {
    final next = (caret + delta).clamp(0, length);
    return next == caret ? this : _with(caret: next);
  }

  static final _control = RegExp(r'[\x00-\x1F\x7F]');

  static String _clean(String value) => value.replaceAll(_control, '');

  TextKeyboardModel _with({
    String? text,
    int? caret,
    KeyboardLayer? layer,
    ShiftState? shift,
    int? row,
    int? column,
    double? anchor,
  }) => TextKeyboardModel._(
    text: text ?? this.text,
    caret: caret ?? this.caret,
    maxLength: maxLength,
    alphabet: alphabet,
    layer: layer ?? this.layer,
    shift: shift ?? this.shift,
    row: row ?? this.row,
    column: column ?? this.column,
    anchor: anchor ?? _anchor,
  );

  @override
  bool operator ==(Object other) =>
      other is TextKeyboardModel &&
      other.text == text &&
      other.caret == caret &&
      other.maxLength == maxLength &&
      other.alphabet == alphabet &&
      other.layer == layer &&
      other.shift == shift &&
      other.row == row &&
      other.column == column &&
      other._anchor == _anchor;

  @override
  int get hashCode => Object.hash(
    text,
    caret,
    maxLength,
    alphabet,
    layer,
    shift,
    row,
    column,
    _anchor,
  );
}
