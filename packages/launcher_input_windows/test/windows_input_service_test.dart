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

  test('XInput positive left-stick Y navigates up', () {
    final pressUp = windowsAxisNavigationEvents(
      previous: 0,
      next: 1,
      negative: NavKey.down,
      positive: NavKey.up,
    );
    expect(pressUp.map((event) => (event.key, event.pressed)),
        [(NavKey.up, true)]);

    final releaseUp = windowsAxisNavigationEvents(
      previous: 1,
      next: 0,
      negative: NavKey.down,
      positive: NavKey.up,
    );
    expect(releaseUp.map((event) => (event.key, event.pressed)),
        [(NavKey.up, false)]);
  });

  test('XInput negative left-stick Y navigates down and center emits release',
      () {
    final pressDown = windowsAxisNavigationEvents(
      previous: 0,
      next: -1,
      negative: NavKey.down,
      positive: NavKey.up,
    );
    expect(pressDown.map((event) => (event.key, event.pressed)),
        [(NavKey.down, true)]);

    final directionChange = windowsAxisNavigationEvents(
      previous: -1,
      next: 1,
      negative: NavKey.down,
      positive: NavKey.up,
    );
    expect(directionChange.map((event) => (event.key, event.pressed)), [
      (NavKey.down, false),
      (NavKey.up, true),
    ]);
  });
}
