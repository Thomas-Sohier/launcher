// Controllers page state: the error banner clears, navigation compares by value.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

void main() {
  test('a working pad clears the error, a later error shows again', () async {
    final service = ManualInputService();
    await service.start([]);
    final container = ProviderContainer(
      overrides: [inputServiceProvider.overrideWithValue(service)],
    );
    addTearDown(() async {
      container.dispose();
      await service.dispose();
    });
    final subscription = container.listen(controllersErrorProvider, (_, _) {});
    ControllersError? error() => subscription.read();
    final notifier = container.read(controllersErrorProvider.notifier);
    const denied = InputDeviceUnavailable(
      '/dev/input/event0',
      InputDeviceFailure.permissionDenied,
    );
    const pad = InputDeviceInfo(eventPath: 'a', name: 'Pad', isGamepad: true);

    notifier.report(denied);
    expect(error()?.kind, ControllersErrorKind.accessDenied);

    // A pad still in error keeps the banner.
    service.setDevices([pad, pad.copyWith(eventPath: 'b', error: 'EACCES')]);
    await pumpEventQueue();
    expect(error(), isNotNull);

    service.setDevices([pad]);
    await pumpEventQueue();
    expect(error(), isNull);

    notifier.report(denied);
    expect(error()?.detail, denied.message);
  });

  test('navigation state compares by value', () {
    // Not const: identity must not be what makes them equal.
    ControllersNavigationState state(int index) =>
        ControllersNavigationState(selectedIndex: index);
    expect(state(1), state(1));
    expect(state(1).hashCode, state(1).hashCode);
    expect(state(1), isNot(state(2)));
    expect(state(1), isNot(state(1).copyWith(sideBySide: true)));
  });
}
