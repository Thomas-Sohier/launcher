import 'package:launcher_input/launcher_input.dart';
import 'package:test/test.dart';

void main() {
  test('navigation and activity work without native libraries', () async {
    final service = ManualInputService();
    final keys = service.onKey.toList();
    final activity = service.onActivity.toList();
    await service.start([Binding.defaultGuide]);
    service.sendKey(NavKey.right);
    service.sendKey(NavKey.right, pressed: false);
    await service.dispose();
    expect((await keys).map((event) => (event.key, event.pressed)), [
      (NavKey.right, true),
      (NavKey.right, false),
    ]);
    expect(await activity, hasLength(2));
  });

  test('input errors are exposed for diagnostics', () async {
    final service = ManualInputService();
    final errors = service.onError.toList();
    await service.start([]);
    service.sendError('Permission denied on /dev/input/event0');
    await service.dispose();
    expect(await errors, ['Permission denied on /dev/input/event0']);
  });

  test('raw input events are exposed for diagnostics', () async {
    final service = ManualInputService();
    final inputs = service.onInput.toList();
    await service.start([]);
    service.sendInput(DeviceInputEvent(
      eventPath: 'manual:pad',
      event: const InputEvent(evKey, GamepadCode.btnSouth, 1),
    ));
    await service.dispose();
    final received = await inputs;
    expect(received.single.eventPath, 'manual:pad');
    expect(received.single.event.code, GamepadCode.btnSouth);
  });

  test('learning consumes the gesture and cancellation restores Guide',
      () async {
    final service = ManualInputService();
    final guides = service.onGuide.toList();
    final learned = service.onLearned.toList();
    await service.start([Binding.defaultGuide]);
    service.learnNext();
    service.sendBinding(Binding.defaultStartSelect);
    expect(service.learning, isFalse);
    service.learnNext();
    service.cancelLearn();
    service.sendBinding(Binding.defaultGuide);
    service.sendBinding(Binding.defaultStartSelect); // Not mapped to Guide.
    await service.dispose();
    expect(await guides, [Binding.defaultGuide]);
    expect(await learned, [Binding.defaultStartSelect]);
  });

  test('device and binding snapshots cannot be mutated by callers', () async {
    final service = ManualInputService();
    final bindings = [Binding.defaultGuide];
    await service.start(bindings);
    bindings.clear();
    expect(service.bindings, hasLength(1));
    final devices = [
      const InputDeviceInfo(
          eventPath: 'manual:pad', name: 'Pad', isGamepad: true)
    ];
    service.setDevices(devices);
    devices.clear();
    expect(service.currentDevices, hasLength(1));
    expect(() => service.currentDevices.clear(), throwsUnsupportedError);
    await service.dispose();
  });

  test('service is single-use and disposal is idempotent', () async {
    final service = ManualInputService();
    expect(() => service.sendKey(NavKey.a), throwsStateError);
    await service.start([]);
    await expectLater(service.start([]), throwsStateError);
    await service.dispose();
    await service.dispose();
    expect(() => service.sendKey(NavKey.a), throwsStateError);
    await expectLater(service.start([]), throwsStateError);
  });
}
