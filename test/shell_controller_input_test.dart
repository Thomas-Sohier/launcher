import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/dock_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/led_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';

class _FakeConfig extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(language: 'fr'),
    sections: const [],
  );
}

void main() {
  test(
    'invalidating hardware sync providers keeps ShellController input active',
    () async {
      final input = ManualInputService();
      await input.start([]);
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(null),
          lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
          compositorWarningProvider.overrideWithValue(null),
          configProvider.overrideWith(_FakeConfig.new),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(input.dispose);
      await container.read(configProvider.future);

      final shell = container.read(shellControllerProvider.notifier);
      expect(container.read(shellControllerProvider), ShellMode.home);

      // Simulate hardware sync providers re-evaluating after startup.
      container
        ..invalidate(ledSyncProvider)
        ..invalidate(rumbleSyncProvider)
        ..invalidate(dockSyncProvider)
        ..invalidate(controllerProfileSyncProvider);
      await pumpEventQueue();

      // ShellController must still receive navigation events from input.
      input
        ..sendKey(NavKey.plus)
        ..sendKey(NavKey.plus, pressed: false);
      await pumpEventQueue();

      expect(
        identical(container.read(shellControllerProvider.notifier), shell),
        isTrue,
      );
    },
  );

  test('ShellController does not ref.watch any *SyncProvider', () {
    final source = File(
      'lib/src/app/shell/shell_controller.dart',
    ).readAsStringSync();
    expect(
      RegExp(r'ref\.watch\([^)]*SyncProvider').hasMatch(source),
      isFalse,
      reason:
          'Hardware sync providers must live in _ShellHost, not be '
          'watched by ShellController.build().',
    );
  });

  test('shouldToastInputError ignores transient evdev errors only', () {
    expect(
      shouldToastInputError(
        'Cannot read input device /dev/input/event21: '
        'FileSystemException: Cannot open evdev node '
        '(Permission denied (EACCES). Is user in the "input" group?)',
      ),
      isFalse,
    );
    expect(
      shouldToastInputError(
        'Cannot read input device /dev/input/event24: '
        'FileSystemException: Cannot open evdev node (POSIX errno: 6)',
      ),
      isFalse,
    );
    expect(shouldToastInputError('InputPlumber: connection lost'), isTrue);
  });
}
