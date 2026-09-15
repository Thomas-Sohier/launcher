import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

void main() {
  test('controller input snapshot tracks buttons, axes and Guide', () {
    const path = 'manual:pad';
    var snapshot = const ControllerInputSnapshot();

    snapshot = snapshot.apply(DeviceInputEvent(
      eventPath: path,
      event: const InputEvent(evKey, GamepadCode.btnSouth, 1),
    ));
    expect(snapshot.buttons, contains(GamepadCode.btnSouth));
    expect(snapshot.guideDetected, isFalse);

    snapshot = snapshot.apply(DeviceInputEvent(
      eventPath: path,
      event: const InputEvent(evAbs, 0, 12000),
    ));
    expect(snapshot.axes[0], 12000);

    snapshot = snapshot.apply(DeviceInputEvent(
      eventPath: path,
      event: const InputEvent(evKey, GamepadCode.btnMode, 1),
    ));
    expect(snapshot.guideDetected, isTrue);

    snapshot = snapshot.apply(DeviceInputEvent(
      eventPath: path,
      event: const InputEvent(evKey, GamepadCode.btnSouth, 0),
    ));
    expect(snapshot.buttons, isNot(contains(GamepadCode.btnSouth)));
  });

  test('controller navigation follows hotplug and closes a removed test',
      () async {
    final service = ManualInputService();
    await service.start([]);
    const first =
        InputDeviceInfo(eventPath: 'manual:one', name: 'One', isGamepad: true);
    const second =
        InputDeviceInfo(eventPath: 'manual:two', name: 'Two', isGamepad: true);
    service.setDevices(const [first, second]);
    final container = ProviderContainer(overrides: [
      inputServiceProvider.overrideWithValue(service),
    ]);
    addTearDown(() async {
      container.dispose();
      await service.dispose();
    });

    final subscription = container.listen(inputDevicesProvider, (_, __) {});
    addTearDown(subscription.close);
    await container.read(inputDevicesProvider.future);
    final navigation = container.read(controllersNavigationProvider.notifier);
    expect(container.read(controllersDevicesProvider), hasLength(2));
    expect(navigation.down(), isTrue);
    navigation.startTest();
    expect(container.read(controllersNavigationProvider).testingDevicePath,
        second.eventPath);

    service.setDevices(const [first]);
    await Future<void>.delayed(Duration.zero);
    await container.pump();
    expect(container.read(controllersDevicesProvider), [first]);
    expect(container.read(controllersNavigationProvider).selectedIndex, 0);
    expect(container.read(controllersNavigationProvider).testingDevicePath,
        isNull);
  });
}
