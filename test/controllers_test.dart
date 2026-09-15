import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';

void main() {
  test('controller input snapshot tracks buttons, axes and Guide', () {
    const path = 'manual:pad';
    var snapshot = const ControllerInputSnapshot();

    snapshot = snapshot.apply(DeviceInputEvent(
      eventPath: path,
      event: const InputEvent(evKey, GamepadCode.btnSouth, 1),
    ));
    expect(snapshot.buttons, contains(GamepadCode.btnSouth));
    expect(snapshot.guideDetected, isFalse);

    snapshot = snapshot.apply(DeviceInputEvent(
      eventPath: path,
      event: const InputEvent(evAbs, 0, 12000),
    ));
    expect(snapshot.axes[0], 12000);

    snapshot = snapshot.apply(DeviceInputEvent(
      eventPath: path,
      event: const InputEvent(evKey, GamepadCode.btnMode, 1),
    ));
    expect(snapshot.guideDetected, isTrue);

    snapshot = snapshot.apply(DeviceInputEvent(
      eventPath: path,
      event: const InputEvent(evKey, GamepadCode.btnSouth, 0),
    ));
    expect(snapshot.buttons, isNot(contains(GamepadCode.btnSouth)));
  });
}
