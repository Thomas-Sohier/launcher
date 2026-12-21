import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

void main() {
  test('controller input snapshot tracks buttons, axes and Guide', () {
    const path = 'manual:pad';
    var snapshot = const ControllerInputSnapshot();

    snapshot = snapshot.apply(
      DeviceInputEvent(
        eventPath: path,
        event: const InputEvent(evKey, GamepadCode.btnSouth, 1),
      ),
    );
    expect(snapshot.buttons, contains(GamepadCode.btnSouth));
    expect(snapshot.guideDetected, isFalse);

    snapshot = snapshot.apply(
      DeviceInputEvent(
        eventPath: path,
        event: const InputEvent(evAbs, 0, 12000),
      ),
    );
    expect(snapshot.axes[0], 12000);

    snapshot = snapshot.apply(
      DeviceInputEvent(
        eventPath: path,
        event: const InputEvent(evKey, GamepadCode.btnMode, 1),
      ),
    );
    expect(snapshot.guideDetected, isTrue);

    snapshot = snapshot.apply(
      DeviceInputEvent(
        eventPath: path,
        event: const InputEvent(evKey, GamepadCode.btnSouth, 0),
      ),
    );
    expect(snapshot.buttons, isNot(contains(GamepadCode.btnSouth)));
  });

  test(
    'per-controller input provider ignores other pads and identical abs',
    () async {
      final service = ManualInputService();
      await service.start([]);
      final container = ProviderContainer(
        overrides: [inputServiceProvider.overrideWithValue(service)],
      );
      addTearDown(() async {
        container.dispose();
        await service.dispose();
      });
      var builds = 0;
      final sub = container.listen(
        controllersInputForProvider('manual:a'),
        (_, __) => builds++,
      );
      addTearDown(sub.close);
      DeviceInputEvent abs(String path, int v) =>
          DeviceInputEvent(eventPath: path, event: InputEvent(evAbs, 0, v));

      service.sendInput(abs('manual:a', 100));
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(builds, 1);
      service.sendInput(abs('manual:a', 100));
      service.sendInput(abs('manual:b', 5));
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(builds, 1);
      service.sendInput(abs('manual:a', 200));
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(builds, 2);
    },
  );

  test(
    'controller navigation follows hotplug and closes a removed test',
    () async {
      final service = ManualInputService();
      await service.start([]);
      const first = InputDeviceInfo(
        eventPath: 'manual:one',
        name: 'One',
        isGamepad: true,
      );
      const second = InputDeviceInfo(
        eventPath: 'manual:two',
        name: 'Two',
        isGamepad: true,
      );
      service.setDevices(const [first, second]);
      final container = ProviderContainer(
        overrides: [inputServiceProvider.overrideWithValue(service)],
      );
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
      expect(
        container.read(controllersNavigationProvider).testingDevicePath,
        second.eventPath,
      );

      service.setDevices(const [first]);
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(container.read(controllersDevicesProvider), [first]);
      expect(container.read(controllersNavigationProvider).selectedIndex, 0);
      expect(
        container.read(controllersNavigationProvider).testingDevicePath,
        isNull,
      );
    },
  );

  testWidgets(
    'controller card opens the clicked device and Guide reassignment works',
    (tester) async {
      var tests = 0;
      var learns = 0;
      var selected = 0;
      const devices = [
        InputDeviceInfo(
          eventPath: 'manual:pad',
          name: 'Test Controller',
          isGamepad: true,
        ),
        InputDeviceInfo(
          eventPath: 'manual:second-pad',
          name: 'Second Controller',
          isGamepad: true,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: Colors.cyan),
            strings: const AppStrings('en'),
            assetsRoot: '',
            child: ControllersPage(
              devices: [devices[0]],
              onSelect: (index) => selected = index,
              onLearnGuide: () => learns++,
              selectedIndex: 0,
              testingDevicePath: devices[0].eventPath,
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('reassign-guide-button')));
      expect(learns, 1);

      await tester.pumpWidget(
        MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: Colors.cyan),
            strings: const AppStrings('en'),
            assetsRoot: '',
            child: ControllersPage(
              devices: devices,
              onSelect: (index) => selected = index,
              onTestDevice: (_) => tests++,
              selectedIndex: 0,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Second Controller'));
      expect(selected, 1);
      expect(tests, 1);
    },
  );
}
