import 'dart:io';

import 'package:launcher_linux_ffi/alsa.dart';
import 'package:test/test.dart';

void main() {
  test('playback rejects unsupported platforms at call time', () {
    expect(AlsaPlayback.open, throwsUnsupportedError);
  }, skip: Platform.isLinux ? 'Unsupported-platform contract' : false);

  test('invalid stream parameters are rejected before any native call', () {
    expect(() => AlsaPlayback.open(sampleRate: 0), throwsArgumentError);
    expect(() => AlsaPlayback.open(channels: 0), throwsArgumentError);
    expect(
        () => AlsaPlayback.open(latency: Duration.zero), throwsArgumentError);
  });

  test('Linux bindings report a missing PCM device with the ALSA reason', () {
    expect(
      () => AlsaPlayback.open(device: 'launcher-test-no-such-device'),
      throwsA(isA<AlsaException>()
          .having((e) => e.device, 'device', 'launcher-test-no-such-device')
          .having((e) => e.code, 'code', isNegative)
          .having((e) => e.message, 'message', contains('Cannot open PCM: '))),
    );
  }, skip: !Platform.isLinux ? 'Requires Linux libasound' : false);
}
