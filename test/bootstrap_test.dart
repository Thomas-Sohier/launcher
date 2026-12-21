import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

class _MemoryConfig extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: const Settings(), sections: const []);

  void changeBinding() =>
      state = AsyncData(state.requireValue.withGuideBinding('KEY_F12'));
}

void main() {
  test(
    'bootstrap timeout aborts the gate instead of leaving it pending',
    () async {
      final input = Completer<void>();
      final sway = Completer<CompositorBoot>();
      final container = ProviderContainer(
        retry: (_, __) => null,
        overrides: [
          bootstrapTimeoutProvider.overrideWithValue(
            const Duration(milliseconds: 20),
          ),
          configProvider.overrideWith(_MemoryConfig.new),
          inputReadyProvider.overrideWith((ref) => input.future),
          compositorBootProvider.overrideWith((ref) => sway.future),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(bootstrapProvider.future),
        throwsA(isA<TimeoutException>()),
      );
      expect(container.read(bootstrapProvider).hasError, isTrue);
    },
  );

  test('saving configuration does not restart the bootstrap gate', () async {
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(_MemoryConfig.new),
        inputReadyProvider.overrideWith((ref) async {}),
        compositorBootProvider.overrideWith(
          (ref) async => const CompositorBootFailure('test'),
        ),
      ],
    );
    addTearDown(container.dispose);
    var notifications = 0;
    container.listen(bootstrapProvider, (_, next) => notifications++);
    await container.read(bootstrapProvider.future);
    final initial = notifications;
    (container.read(configProvider.notifier) as _MemoryConfig).changeBinding();
    await container.pump();
    expect(notifications, initial);
    expect(container.read(bootstrapProvider).hasValue, isTrue);
  });
}
