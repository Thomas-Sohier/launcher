import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/settings/models/arguments_text.dart';

void main() {
  test('spaces separate, quotes group, a backslash takes the next one', () {
    expect(parseArguments(''), isEmpty);
    expect(parseArguments('   '), isEmpty);
    expect(parseArguments('run  --branch=stable '), ['run', '--branch=stable']);
    expect(parseArguments('"two words" one'), ['two words', 'one']);
    expect(parseArguments('--name="My Game"'), ['--name=My Game']);
    expect(parseArguments(r'two\ words \" \\'), ['two words', '"', r'\']);
    expect(parseArguments('""'), ['']);
    expect(parseArguments('a "" b'), ['a', '', 'b']);
    expect(parseArguments(r"l'été $HOME ; rm *"), [
      "l'été",
      r'$HOME',
      ';',
      'rm',
      '*',
    ]);
  });

  test('an unclosed quote or a lone backslash is refused', () {
    for (final line in ['"two words', 'a "', r'a\', r'"a\"']) {
      expect(() => parseArguments(line), throwsFormatException, reason: line);
    }
  });

  test('joining quotes only what needs it', () {
    expect(
      joinArguments(['run', 'My Game', '', r'C:\x', 'say "hi"']),
      ['run', '"My Game"', '""', r'C:\\x', r'"say \"hi\""'].join(' '),
    );
  });

  test('every list survives the round trip', () {
    const fixed = [
      <String>[],
      [''],
      ['', ''],
      [' '],
      ['"'],
      [r'\'],
      [r'\"'],
      ['a\nb', '\t', '\u00a0', 'é 日本 🎮'],
      ["'single'", r'end\', 'end"'],
    ];
    const alphabet = ['a', ' ', '"', r'\', "'", 'é', '🎮', '\n', '='];
    final random = Random(1);
    final lists = [
      ...fixed,
      for (var i = 0; i < 500; i++)
        [
          for (var a = random.nextInt(4); a > 0; a--)
            [
              for (var c = random.nextInt(6); c > 0; c--)
                alphabet[random.nextInt(alphabet.length)],
            ].join(),
        ],
    ];
    for (final list in lists) {
      expect(parseArguments(joinArguments(list)), list, reason: '$list');
    }
  });
}
