import 'package:launcher_audio/launcher_audio.dart';
import 'package:test/test.dart';

void main() {
  // On Linux the missing PCM fails inside libasound; elsewhere the bindings
  // refuse the platform. Either way only the contract's exception escapes.
  test('ALSA failures arrive as SoundOutputException', () {
    expect(
      () => const LinuxSoundOutput().open(
        device: 'launcher-test-no-such-device',
        sampleRate: 48000,
        latency: const Duration(milliseconds: 40),
      ),
      throwsA(
        isA<SoundOutputException>().having(
          (e) => e.message,
          'message',
          isNotEmpty,
        ),
      ),
    );
  });

  test('the fallback output refuses to open with a reason', () {
    expect(
      () => const UnsupportedSoundOutput().open(
        device: 'default',
        sampleRate: 48000,
        latency: const Duration(milliseconds: 40),
      ),
      throwsA(isA<SoundOutputException>()),
    );
  });
}
