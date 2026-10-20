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
}
