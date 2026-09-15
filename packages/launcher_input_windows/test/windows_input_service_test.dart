import 'dart:io';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_windows/launcher_input_windows.dart';
import 'package:test/test.dart';

void main() {
  test('service can be disposed without loading XInput', () async {
    final InputService service = WindowsInputService();
    expect(service.currentDevices, isEmpty);
    final keys = service.onKey.toList();

    await service.dispose();
    await service.dispose();

    expect(await keys, isEmpty);
    await expectLater(service.start(const []), throwsStateError);
  });

  test('non-Windows hosts reject startup before loading native code', () async {
    final service = WindowsInputService();
    await expectLater(service.start(const []), throwsUnsupportedError);
    await service.dispose();
  }, skip: Platform.isWindows ? 'Native-platform contract' : false);
}
