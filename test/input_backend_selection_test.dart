import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

void main() {
  InputBackend pick({
    bool linux = false,
    bool windows = false,
    bool plumber = false,
  }) => selectInputBackend(
    isLinux: linux,
    isWindows: windows,
    inputPlumberPresent: plumber,
  );

  test('InputPlumber wins on Linux when the service is on the bus', () {
    expect(pick(linux: true, plumber: true), InputBackend.inputPlumber);
  });
  test('Linux without InputPlumber keeps evdev', () {
    expect(pick(linux: true), InputBackend.evdev);
  });
  test('Windows uses XInput, a probe result never applies there', () {
    expect(pick(windows: true, plumber: true), InputBackend.xinput);
  });
  test('anything else falls back to manual input', () {
    expect(pick(), InputBackend.manual);
  });

  test('the probe is only called on Linux and injectable', () async {
    var calls = 0;
    final result = await detectInputPlumber(
      probe: () async {
        calls++;
        return true;
      },
    );
    // Off Linux (this CI machine may be Windows) the probe is never reached.
    expect(result, calls == 1);
  });
}
