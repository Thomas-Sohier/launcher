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

  group('on Linux', () {
    test('a sleeping worker obeys a command and stops at once', () async {
      final service = LinuxInputService();
      final devices = service.onDevices.first;
      await service.start([]);
      await devices.timeout(const Duration(seconds: 2));
      // Let it fall asleep: only the wake-up signal can reach it.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final clock = Stopwatch()..start();
      final result =
          await service.acquireIsolation(timeout: const Duration(seconds: 1));
      if (result.acquired) await service.releaseIsolation();
      expect(result.code, isNot(InputIsolationResultCode.notStarted));
      await service.dispose();
      expect(clock.elapsedMilliseconds, lessThan(3500));
    });

    test('disposing during start does not leave a sleeping worker', () async {
      final service = LinuxInputService();
      final starting = service.start([]);
      final failed = expectLater(starting, throwsA(anything));
      await service.dispose().timeout(const Duration(seconds: 3));
      await failed;
    });

    test('the passive reader stops while asleep', () async {
      final source =
          EvdevPassiveKeySource([const PassiveKeyRule(r'^no such$', {})]);
      final done = source.events.drain<void>();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await source.close().timeout(const Duration(seconds: 2));
      await done;
    });
  }, skip: Platform.isLinux ? false : 'Requires Linux');
}
