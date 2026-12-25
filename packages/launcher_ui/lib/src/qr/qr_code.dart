// QR code of a short text (ISO/IEC 18004): bytes only, error correction M,
// versions 1 to 6. That is enough for a link, and leaves out what only the
// larger symbols need (version information, uneven blocks).

import 'dart:convert';

import 'package:flutter/foundation.dart';

@immutable
class QrCode {
  const QrCode._(this.size, this._dark);

  /// Throws [ArgumentError] when [text] is longer than [maxBytes] in UTF-8.
  factory QrCode.encode(String text) {
    final bytes = utf8.encode(text);
    final version =
        _versions.indexWhere((v) => bytes.length <= v.dataLength - 2) + 1;
    if (version == 0) {
      throw ArgumentError.value(bytes.length, 'text', 'More than $maxBytes');
    }
    final layout = _versions[version - 1];
    final symbol = _Symbol(version)
      ..placeData(layout.interleaved(_dataCodewords(bytes, layout.dataLength)));
    return QrCode._(symbol.size, symbol.masked());
  }

  static const int maxBytes = 106;

  /// Modules on a side, without the light margin of [quietZone] modules a
  /// reader needs around them.
  final int size;
  static const int quietZone = 4;

  final Uint8List _dark;

  bool isDark(int row, int column) => _dark[row * size + column] == 1;

  @override
  bool operator ==(Object other) =>
      other is QrCode && other.size == size && listEquals(other._dark, _dark);

  @override
  int get hashCode => Object.hash(size, Object.hashAll(_dark));
}

/// Codewords of one version at level M; its blocks are all the same length.
class _Version {
  const _Version(this.total, {required this.correction, required this.blocks});

  final int total;

  /// Error correction codewords of each block.
  final int correction;
  final int blocks;

  int get dataLength => total - correction * blocks;

  /// [data] cut into blocks, each with its correction, one codeword of each
  /// block in turn.
  Uint8List interleaved(Uint8List data) {
    final length = dataLength ~/ blocks;
    final parts = [
      for (var b = 0; b < blocks; b++)
        Uint8List.sublistView(data, b * length, (b + 1) * length),
    ];
    final corrections = [
      for (final part in parts) _correction(part, correction),
    ];
    return Uint8List.fromList([
      for (var i = 0; i < length; i++)
        for (final part in parts) part[i],
      for (var i = 0; i < correction; i++)
        for (final part in corrections) part[i],
    ]);
  }
}

const _versions = [
  _Version(26, correction: 10, blocks: 1),
  _Version(44, correction: 16, blocks: 1),
  _Version(70, correction: 26, blocks: 1),
  _Version(100, correction: 18, blocks: 2),
  _Version(134, correction: 24, blocks: 2),
  _Version(172, correction: 16, blocks: 4),
];

/// Mode (4 bits), length (8 bits), the bytes, 4 bits of end, then padding.
Uint8List _dataCodewords(List<int> bytes, int length) {
  final data = Uint8List(length);
  data[0] = 0x40 | bytes.length >> 4;
  data[1] = (bytes.length & 0xF) << 4;
  for (final (i, byte) in bytes.indexed) {
    data[i + 1] |= byte >> 4;
    data[i + 2] = (byte & 0xF) << 4;
  }
  for (var i = bytes.length + 2; i < length; i++) {
    data[i] = (i - bytes.length).isEven ? 0xEC : 0x11;
  }
  return data;
}

/// Product in the field GF(256) of the standard (polynomial 0x11D).
int _times(int a, int b) {
  var product = 0;
  for (var bit = 7; bit >= 0; bit--) {
    product = product << 1 ^ (product >> 7) * 0x11D;
    product ^= (b >> bit & 1) * a;
  }
  return product;
}

/// Reed-Solomon remainder of [data] over [length] codewords.
Uint8List _correction(Uint8List data, int length) {
  final generator = Uint8List(length)..[length - 1] = 1;
  var root = 1;
  for (var i = 0; i < length; i++) {
    for (var j = 0; j < length; j++) {
      generator[j] =
          _times(generator[j], root) ^ (j + 1 < length ? generator[j + 1] : 0);
    }
    root = _times(root, 2);
  }
  final remainder = Uint8List(length);
  for (final byte in data) {
    final factor = byte ^ remainder[0];
    remainder
      ..setRange(0, length - 1, remainder, 1)
      ..[length - 1] = 0;
    for (var i = 0; i < length; i++) {
      remainder[i] ^= _times(generator[i], factor);
    }
  }
  return remainder;
}

/// The modules being laid out: fixed patterns, data, then the mask.
class _Symbol {
  _Symbol(int version)
    : size = 17 + 4 * version,
      _modules = Uint8List((17 + 4 * version) * (17 + 4 * version)),
      _fixed = Uint8List((17 + 4 * version) * (17 + 4 * version)) {
    for (var i = 0; i < size; i++) {
      _fix(6, i, i.isEven);
      _fix(i, 6, i.isEven);
    }
    for (final (row, column) in [(3, 3), (3, size - 4), (size - 4, 3)]) {
      _square(row, column, radius: 4, isDark: (d) => d != 2 && d != 4);
    }
    if (version > 1) {
      _square(size - 7, size - 7, radius: 2, isDark: (d) => d != 1);
    }
    // Reserved now, written again with the chosen mask.
    _format(0);
  }

  final int size;
  final Uint8List _modules;

  /// 1 where the module is not data.
  final Uint8List _fixed;

  void _fix(int row, int column, bool dark) {
    _modules[row * size + column] = dark ? 1 : 0;
    _fixed[row * size + column] = 1;
  }

  /// Concentric squares, dark by their distance to the centre.
  void _square(
    int row,
    int column, {
    required int radius,
    required bool Function(int distance) isDark,
  }) {
    for (var dr = -radius; dr <= radius; dr++) {
      for (var dc = -radius; dc <= radius; dc++) {
        final (r, c) = (row + dr, column + dc);
        if (r < 0 || c < 0 || r >= size || c >= size) continue;
        final distance = dr.abs() > dc.abs() ? dr.abs() : dc.abs();
        _fix(r, c, isDark(distance));
      }
    }
  }

  /// Level M and [mask], protected, written twice around the corners.
  void _format(int mask) {
    var remainder = mask << 10;
    for (var bit = 14; bit >= 10; bit--) {
      if (remainder >> bit & 1 == 1) remainder ^= 0x537 << (bit - 10);
    }
    final bits = (mask << 10 | remainder) ^ 0x5412;
    for (var i = 0; i < 15; i++) {
      final dark = bits >> i & 1 == 1;
      // Down the ninth column, then along the ninth row, around the timing.
      if (i < 8) {
        _fix(i < 6 ? i : i + 1, 8, dark);
        _fix(8, size - 1 - i, dark);
      } else {
        _fix(8, i == 8 ? 7 : 14 - i, dark);
        _fix(size - 15 + i, 8, dark);
      }
    }
    _fix(size - 8, 8, true);
  }

  /// [codewords] in pairs of columns from the right, up then down.
  void placeData(Uint8List codewords) {
    var bit = 0;
    var up = true;
    for (var right = size - 1; right > 0; right -= 2) {
      if (right == 6) right--;
      for (var step = 0; step < size; step++) {
        final row = up ? size - 1 - step : step;
        for (final column in [right, right - 1]) {
          final at = row * size + column;
          if (_fixed[at] == 1) continue;
          // The few modules left over stay light.
          if (bit < codewords.length * 8) {
            _modules[at] = codewords[bit >> 3] >> (7 - bit % 8) & 1;
          }
          bit++;
        }
      }
      up = !up;
    }
  }

  /// The modules under the mask that reads best.
  Uint8List masked() {
    Uint8List? best;
    var lowest = 0;
    for (var mask = 0; mask < 8; mask++) {
      _format(mask);
      final candidate = Uint8List.fromList(_modules);
      for (var row = 0; row < size; row++) {
        for (var column = 0; column < size; column++) {
          final at = row * size + column;
          if (_fixed[at] == 0 && _flips(mask, row, column)) candidate[at] ^= 1;
        }
      }
      final penalty = _penalty(candidate);
      if (best == null || penalty < lowest) {
        best = candidate;
        lowest = penalty;
      }
    }
    return best!;
  }

  static bool _flips(int mask, int row, int column) => switch (mask) {
    0 => (row + column).isEven,
    1 => row.isEven,
    2 => column % 3 == 0,
    3 => (row + column) % 3 == 0,
    4 => (row ~/ 2 + column ~/ 3).isEven,
    5 => row * column % 2 + row * column % 3 == 0,
    6 => (row * column % 2 + row * column % 3).isEven,
    _ => ((row + column) % 2 + row * column % 3).isEven,
  };

  /// What makes a symbol hard to read: long runs, blocks of one colour,
  /// look-alikes of the corner squares, too much of one colour.
  int _penalty(Uint8List modules) {
    var penalty = 0;
    for (final (along, across) in [(1, size), (size, 1)]) {
      for (var line = 0; line < size; line++) {
        var run = 0;
        var previous = -1;
        var window = 0;
        for (var i = 0; i < size; i++) {
          final module = modules[line * across + i * along];
          run = module == previous ? run + 1 : 1;
          previous = module;
          if (run == 5) penalty += 3;
          if (run > 5) penalty++;
          window = (window << 1 | module) & 0x7FF;
          if (i >= 10 && (window == 0x5D0 || window == 0x05D)) penalty += 40;
        }
      }
    }
    var dark = 0;
    for (var row = 0; row < size; row++) {
      for (var column = 0; column < size; column++) {
        final at = row * size + column;
        dark += modules[at];
        if (row + 1 == size || column + 1 == size) continue;
        final sum =
            modules[at] +
            modules[at + 1] +
            modules[at + size] +
            modules[at + size + 1];
        if (sum % 4 == 0) penalty += 3;
      }
    }
    final percent = dark * 100 / (size * size);
    return penalty + (percent - 50).abs() ~/ 5 * 10;
  }
}
