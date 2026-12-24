import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/idle/application/screen_arbiter.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/dock_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/led_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

class _FakeConfig extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(language: 'fr'),
    sections: const [],
  );
}

class _Blanker extends ScreenBlanker {
  _Blanker()
    : super(
        screens: ScreenArbiter(const UnsupportedScreenPower()),
        readBrightness: () async => null,
        writeBrightness: (_) async {},
      );

  final pressed = <Object>[];

  @override
  bool press(Object key) {
    pressed.add(key);
    return super.press(key);
  }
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

  group('rebuild', () {
    Future<(ProviderContainer, ManualInputService, List<_Blanker>)>
    shell() async {
      final input = ManualInputService();
      await input.start([]);
      final blankers = <_Blanker>[];
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(null),
          lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
          compositorWarningProvider.overrideWithValue(null),
          configProvider.overrideWith(_FakeConfig.new),
          screenBlankerProvider.overrideWith((ref) {
            blankers.add(_Blanker());
            return blankers.last;
          }),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(input.dispose);
      await container.read(configProvider.future);
      container.listen(shellControllerProvider, (_, _) {});
      return (container, input, blankers);
    }

    Future<void> tap(ManualInputService input, NavKey key) async {
      input
        ..sendKey(key)
        ..sendKey(key, pressed: false);
      await pumpEventQueue();
    }

    test('the current blanker is followed', () async {
      final (container, input, blankers) = await shell();

      container.invalidate(screenBlankerProvider);
      await pumpEventQueue();
      await tap(input, NavKey.down);

      expect(container.read(shellControllerProvider), ShellMode.home);
      expect(blankers, hasLength(2));
      expect(blankers.first.pressed, isEmpty);
      expect(blankers.last.pressed, [NavKey.down]);
    });

    test('a rebuilt shell keeps its page and handles a key once', () async {
      final (container, input, blankers) = await shell();
      container.read(shellControllerProvider.notifier).openSettings();

      container.invalidate(shellControllerProvider);
      await pumpEventQueue();
      expect(container.read(shellControllerProvider), ShellMode.settings);
      final before = container.read(settingsNavProvider).categoryIndex;
      await tap(input, NavKey.down);

      expect(container.read(settingsNavProvider).categoryIndex, before + 1);
      expect(blankers.single.pressed, [NavKey.down]);
    });
  });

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

  group('input errors', () {
    Future<(ProviderContainer, ManualInputService)> shellWith({
      required bool inputPlumber,
      List<InputError> beforeShell = const [],
    }) async {
      final input = ManualInputService();
      await input.start([]);
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          inputPlumberPresentProvider.overrideWithValue(inputPlumber),
          appControllerProvider.overrideWithValue(null),
          lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
          compositorWarningProvider.overrideWithValue(null),
          configProvider.overrideWith(_FakeConfig.new),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(input.dispose);
      await container.read(configProvider.future);
      beforeShell.forEach(input.sendError);
      container.read(shellControllerProvider);
      await pumpEventQueue();
      return (container, input);
    }

    Future<List<String>> toasts(
      List<InputError> errors, {
      bool inputPlumber = false,
    }) async {
      final (container, input) = await shellWith(inputPlumber: inputPlumber);
      final shown = <String>[];
      container.listen(toastProvider, (_, toast) {
        if (toast != null) shown.add(toast.message);
      });
      errors.forEach(input.sendError);
      await pumpEventQueue();
      return shown;
    }

    InputDeviceUnavailable node(int number, InputDeviceFailure reason) =>
        InputDeviceUnavailable('/dev/input/event$number', reason);

    test('a vanished device stays silent', () async {
      expect(await toasts([node(1, InputDeviceFailure.vanished)]), isEmpty);
    });

    test('refused nodes show one toast naming the input group', () async {
      final shown = await toasts([
        for (var i = 0; i < 10; i++)
          node(i, InputDeviceFailure.permissionDenied),
      ]);
      expect(shown, hasLength(1));
      expect(shown.single, contains('« input »'));
    });

    test('refused nodes are expected under InputPlumber', () async {
      final shown = await toasts([
        node(1, InputDeviceFailure.permissionDenied),
      ], inputPlumber: true);
      expect(shown, isEmpty);
    });

    test('other failures are shown, with or without InputPlumber', () async {
      for (final inputPlumber in [false, true]) {
        final shown = await toasts([
          node(21, InputDeviceFailure.other),
        ], inputPlumber: inputPlumber);
        expect(shown.single, contains('/dev/input/event21'));
        expect(
          await toasts([
            const InputBackendError('InputPlumber: connection lost'),
          ], inputPlumber: inputPlumber),
          ['InputPlumber: connection lost'],
        );
      }
    });

    test('an error reported before the shell listens is not lost', () async {
      final (container, _) = await shellWith(
        inputPlumber: false,
        beforeShell: [node(1, InputDeviceFailure.permissionDenied)],
      );
      expect(container.read(toastProvider)?.message, contains('« input »'));
    });
  });
}
