import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';

/// Produced by this encoder, then compared module by module with the `qrcode`
/// package of npm and read back by `jsQR`, like texts of every length from 1
/// to [QrCode.maxBytes].
const _link = '''
#######.....##.#...#..#######
#.....#....#.###.##.#.#.....#
#.###.#.###..#.##.##..#.###.#
#.###.#.####..#####.#.#.###.#
#.###.#.##......#..#..#.###.#
#.....#.####...##.#...#.....#
#######.#.#.#.#.#.#.#.#######
........##..#.#.....#........
#.#####........####.#.#####..
...#.#..#...###.#..#..#.#...#
.....###.#..####..#....##....
.#......#..###....##.##.#..#.
#.##..###..##.########.#.##..
#.#..#.#..###...####..#.#.#.#
.#....##.#.....###...##...#..
.....#.#.#....##.....#.#...#.
##.#..##.###...###..##....#..
##.###..#.#..##.####.##.###.#
#.##..####.#.######.#.#..##..
#.###...#.####.#....###.#..#.
#.###.#.#.##..#.###.#####.###
........#.###......##...#####
#######..#.#...#.#.##.#.###..
#.....#.#..#..##....#...#..#.
#.###.#.#...#..###..#######..
#.###.#.##.#..#.###.##.#...##
#.###.#.#.#..###...##.#.##.#.
#.....#.............##.##..#.
#######.##...#.####......##..
''';

String _drawn(QrCode code) {
  final drawing = StringBuffer();
  for (var row = 0; row < code.size; row++) {
    for (var column = 0; column < code.size; column++) {
      drawing.write(code.isDark(row, column) ? '#' : '.');
    }
    drawing.writeln();
  }
  return '$drawing';
}

void main() {
  test('a link becomes the reference symbol', () {
    final code = QrCode.encode('http://192.168.1.50:43210/k7m2p9qrst');
    expect(_drawn(code), _link);
  });

  test('the symbol grows with the text, up to its limit', () {
    int size(int bytes) => QrCode.encode('a' * bytes).size;
    expect(
      [
        for (final n in [14, 15, 26, 27, 42, 43, 62, 63, 84, 85, 106]) size(n),
      ],
      [21, 25, 25, 29, 29, 33, 33, 37, 37, 41, 41],
    );
    expect(() => QrCode.encode('a' * 107), throwsArgumentError);
    expect(() => QrCode.encode('é' * 54), throwsArgumentError);
  });

  test('same text, same code', () {
    expect(QrCode.encode('a'), QrCode.encode('a'));
    expect(QrCode.encode('a'), isNot(QrCode.encode('b')));
  });
}
