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

  test(
      'Linux capability contract does not claim universal hotplug or SDL coverage',
      () {
    final service = LinuxInputService();
    expect(service.isolationCapabilities.evdevGrab, Platform.isLinux);
    expect(service.isolationCapabilities.neutralState, Platform.isLinux);
    expect(service.isolationCapabilities.continuousHotplugCoverage, isFalse);
    expect(
      service.isolationCapabilities.satisfies(
        const InputIsolationRequirements(requireHotplugCoverage: true),
      ),
      isFalse,
    );
  });

  test('isolation requests before startup are acknowledged as unsafe',
      () async {
    final service = LinuxInputService();
    final result = await service.acquireIsolation();
    expect(result.code, InputIsolationResultCode.notStarted);
    await service.dispose();
  });

  test('worker acknowledges the acquire/release protocol on an empty backend',
      () async {
    final service = LinuxInputService();
    await service.start([]);
    final acquired = await service.acquireIsolation(
        timeout: const Duration(milliseconds: 200));
    if (acquired.acquired) {
      expect(service.isolationState, InputIsolationState.acquired);
      final released = await service.releaseIsolation(
          generation: acquired.generation,
          timeout: const Duration(milliseconds: 200));
      expect(released.code, InputIsolationResultCode.released);
    } else {
      expect(
        acquired.code,
        anyOf(
          InputIsolationResultCode.failed,
          InputIsolationResultCode.timeout,
          InputIsolationResultCode.unsupported,
        ),
      );
    }
    await service.dispose();
  });

  test('Windows and other hosts reject Linux startup explicitly', () async {
    final service = LinuxInputService();
    await expectLater(service.start([]), throwsUnsupportedError);
    await service.dispose();
  }, skip: Platform.isLinux ? 'Unsupported-platform contract' : false);
}
