import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';

TextKeyboardModel _model({
  String text = '',
  int? maxLength,
  KeyboardAlphabet alphabet = KeyboardAlphabet.azerty,
}) => TextKeyboardModel(text: text, maxLength: maxLength, alphabet: alphabet);

/// Moves the cursor onto the key showing [label] and presses it.
TextKeyboardModel _tap(TextKeyboardModel model, String label) {
  for (final (row, keys) in model.rows.indexed) {
    for (final (column, key) in keys.indexed) {
      if (key.toString() == label) return model.focus(row, column).press();
    }
  }
  fail('no key "$label" on the ${model.layer.name} layer');
}

void main() {
  group('layouts', () {
    test('every row of every layer fills the grid', () {
      for (final alphabet in KeyboardAlphabet.values) {
        for (final layer in KeyboardLayer.values) {
          final rows = KeyboardLayout.rows(alphabet, layer);
          expect(rows, hasLength(6), reason: '$alphabet $layer');
          for (final row in rows) {
            expect(
              row.fold(0, (sum, key) => sum + key.width),
              KeyboardLayout.columns,
              reason: '$alphabet $layer $row',
            );
          }
        }
      }
    });

    test('AZERTY and QWERTY hold the whole alphabet', () {
      for (final alphabet in KeyboardAlphabet.values) {
        final keys = KeyboardLayout.rows(
          alphabet,
          KeyboardLayer.letters,
        ).expand((row) => row).map((key) => key.value).toSet();
        expect(keys, containsAll('abcdefghijklmnopqrstuvwxyz'.split('')));
        expect(keys, containsAll('0123456789'.split('')));
        expect(keys, containsAll('é è ê à â ç ù û î ï ô ë œ'.split(' ')));
      }
      expect(
        KeyboardLayout.rows(
          KeyboardAlphabet.azerty,
          KeyboardLayer.letters,
        )[1].first.value,
        'a',
      );
      expect(
        KeyboardLayout.rows(
          KeyboardAlphabet.qwerty,
          KeyboardLayer.letters,
        )[1].first.value,
        'q',
      );
    });

    test('the symbols layer types a command line', () {
      final keys = KeyboardLayout.rows(
        KeyboardAlphabet.azerty,
        KeyboardLayer.symbols,
      ).expand((row) => row).map((key) => key.value).toSet();
      expect(
        keys,
        containsAll(
          r'''/ \ - _ . , : ; = + ' " ( ) [ ] { } < > | & $ % # @ ! ? * ~ ^ `'''
              .split(' '),
        ),
      );
    });
  });

  group('cursor', () {
    test('starts on the first letter', () {
      expect(_model().focusedKey.value, 'a');
    });

    test('wraps within a row, stops at the top and bottom', () {
      var model = _model().move(KeyDirection.left);
      expect(model.focusedKey.value, '/');
      model = model.move(KeyDirection.right);
      expect(model.focusedKey.value, 'a');
      model = model.move(KeyDirection.up);
      expect(model.focusedKey.value, '1');
      expect(identical(model.move(KeyDirection.up), model), isTrue);
    });

    test('lands on the nearest key between rows of different widths', () {
      // « n » sits above the space bar: down and back up returns to it.
      var model = _model().focus(3, 6);
      expect(model.focusedKey.value, 'n');
      model = model.move(KeyDirection.down).move(KeyDirection.down);
      expect(model.focusedKey.kind, VirtualKeyKind.space);
      expect(identical(model.move(KeyDirection.down), model), isTrue);
      model = model.move(KeyDirection.up).move(KeyDirection.up);
      expect(model.focusedKey.value, 'n');
    });

    test('a horizontal move sets where vertical ones aim', () {
      var model = _model().focus(5, 2);
      expect(model.focusedKey.kind, VirtualKeyKind.space);
      model = model.move(KeyDirection.right);
      expect(model.focusedKey.kind, VirtualKeyKind.caretRight);
      model = model.move(KeyDirection.up);
      expect(model.focusedKey.value, 'ï');
    });
  });

  group('shift and layers', () {
    test('one shift press capitalises one letter', () {
      var model = _tap(_model(), 'shift');
      expect(model.shift, ShiftState.once);
      model = _tap(model, 'É');
      expect(model.shift, ShiftState.off);
      model = _tap(model, 'a');
      expect(model.text, 'Éa');
    });

    test('two presses lock it, a third one releases it', () {
      var model = _tap(_tap(_model(), 'shift'), 'shift');
      expect(model.shift, ShiftState.locked);
      model = _tap(_tap(model, 'A'), 'Œ');
      expect(model.text, 'AŒ');
      expect(_tap(model, 'shift').shift, ShiftState.off);
    });

    test('the layer key stays under the cursor', () {
      var model = _tap(_model(), 'layer');
      expect(model.layer, KeyboardLayer.symbols);
      expect(model.focusedKey.kind, VirtualKeyKind.layer);
      model = _tap(model, '--');
      model = model.press();
      expect(model.text, '----');
      expect(_tap(model, 'layer').layer, KeyboardLayer.letters);
    });
  });

  group('text', () {
    test('types at the caret', () {
      var model = _model(text: 'ac').moveCaret(-1);
      model = model.insert('b');
      expect(model.text, 'abc');
      expect(model.caret, 2);
      expect(model.backspace().text, 'ac');
      expect(model.deleteForward().text, 'ab');
    });

    test('an accent or an emoji is one character', () {
      // Decomposed é (two code points) and a family (seven).
      const text = 'e\u0301👨‍👩‍👧‍👦';
      final model = _model(text: text);
      expect(model.length, 2);
      expect(model.backspace().text, 'e\u0301');
      expect(model.backspace().backspace().text, '');
      expect(model.moveCaret(-1).beforeCaret, 'e\u0301');
    });

    test('a combining mark merges with the letter before it', () {
      final model = _model(text: 'e').insert('\u0301');
      expect(model.length, 1);
      expect(model.caret, 1);
    });

    test('never grows past the maximum length', () {
      var model = _model(text: 'abcdef', maxLength: 4);
      expect(model.text, 'abcd');
      expect(identical(model.insert('x'), model), isTrue);
      model = model.backspace().insert('👍xyz');
      expect(model.text, 'abc👍');
      expect(model.isFull, isTrue);
    });

    test('control characters are dropped', () {
      expect(_model(text: 'a\nb\t').text, 'ab');
      final model = _model();
      expect(identical(model.insert('\r'), model), isTrue);
    });

    test('an intent with no effect returns the same instance', () {
      final model = _model();
      expect(identical(model.backspace(), model), isTrue);
      expect(identical(model.moveCaret(-1), model), isTrue);
      expect(identical(model.moveCaret(1), model), isTrue);
      expect(identical(model.deleteForward(), model), isTrue);
    });

    test('keys of the grid drive the text and the caret', () {
      var model = _tap(_tap(_model(text: 'ab'), 'caretLeft'), 'space');
      expect(model.text, 'a b');
      model = _tap(model, 'backspace');
      expect(model.text, 'ab');
      model = _tap(_tap(model, 'caretRight'), 'c');
      expect(model.text, 'abc');
      // OK is the caller's.
      final ok = model.focus(5, 4);
      expect(identical(ok.press(), ok), isTrue);
    });
  });
}
