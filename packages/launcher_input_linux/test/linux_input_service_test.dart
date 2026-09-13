import 'dart:io';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_linux/launcher_input_linux.dart';
import 'package:test/test.dart';

void main() {
  test('backend can be constructed and disposed without opening native devices',
      () async {
    final InputService service = LinuxInputService();
    expect(service.currentDevices, isEmpty);
    final events = service.onKey.toList();
    await service.dispose();
    await service.dispose();
    expect(await events, isEmpty);
    await expectLater(service.start([]), throwsStateError);
  });

  test('Windows and other hosts reject Linux startup explicitly', () async {
    final service = LinuxInputService();
    await expectLater(service.start([]), throwsUnsupportedError);
    await service.dispose();
  }, skip: Platform.isLinux ? 'Unsupported-platform contract' : false);
}
