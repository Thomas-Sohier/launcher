@TestOn('linux')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:launcher_linux_ffi/small_file.dart';
import 'package:test/test.dart';

void main() {
  test('reads a file of any size, empty included', () {
    final dir = Directory.systemTemp.createTempSync('small_file');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final size in [0, 1, 4096, 10000]) {
      final bytes = Uint8List.fromList(List.generate(size, (i) => i & 0xff));
      final file = File('${dir.path}/é $size')..writeAsBytesSync(bytes);
      expect(readSmallFile(file.path), bytes);
    }
  });

  test('reads /proc, whose files announce no size', () {
    expect(readSmallFile('/proc/self/stat'), isNotEmpty);
  });

  test('null for what is missing or not a file', () {
    expect(readSmallFile('/nonexistent/file'), isNull);
    expect(readSmallFile('/proc'), isNull);
  });
}
