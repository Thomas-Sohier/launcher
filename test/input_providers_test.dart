import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

void main() {
  test(
    'late Riverpod subscribers receive cached devices and subsequent changes',
    () async {
      final service = ManualInputService();
      await service.start([]);
      service.setDevices(const [
        InputDeviceInfo(eventPath: 'manual:pad', name: 'Pad', isGamepad: true),
      ]);
      final container = ProviderContainer(
        overrides: [inputServiceProvider.overrideWithValue(service)],
      );
      final subscription = container.listen(inputDevicesProvider, (_, next) {});
      expect(await container.read(inputDevicesProvider.future), hasLength(1));
      expect(container.read(gamepadCountProvider), 1);
      service.setDevices([]);
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(container.read(gamepadCountProvider), 0);
      subscription.close();
      container.dispose();
      await service.dispose();
    },
  );

  test(
    'connectedGamepadsProvider and gamepadCountProvider exclude virtualTarget',
    () async {
      final service = ManualInputService();
      await service.start([]);
      service.setDevices(const [
        InputDeviceInfo(
          eventPath: 'inputplumber:CompositeDevice0',
          name: 'Legion Go',
          isGamepad: true,
          origin: InputDeviceOrigin.builtin,
          virtualTarget: 'ds5',
        ),
        InputDeviceInfo(
          eventPath: '/dev/input/event15',
          name: 'Sony Interactive Entertainment DualSense Wireless Controller',
          isGamepad: true,
          origin: InputDeviceOrigin.virtualTarget,
        ),
        InputDeviceInfo(
          eventPath: '/dev/input/event20',
          name: '8BitDo Pro 2',
          isGamepad: true,
        ),
      ]);
      final container = ProviderContainer(
        overrides: [inputServiceProvider.overrideWithValue(service)],
      );
      addTearDown(() async {
        container.dispose();
        await service.dispose();
      });
      final subscription = container.listen(inputDevicesProvider, (_, _) {});
      addTearDown(subscription.close);
      await container.read(inputDevicesProvider.future);
      expect(container.read(gamepadCountProvider), 2);
      expect(
        container.read(connectedGamepadsProvider).map((d) => d.name).toList(),
        ['Legion Go', '8BitDo Pro 2'],
      );
    },
  );
}
