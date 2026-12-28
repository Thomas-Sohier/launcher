import 'package:launcher_audio/launcher_audio.dart';
import 'package:test/test.dart';

void main() {
  group('renderSoundEffect', () {
    test('synthesizes non-empty bounded PCM samples for startup', () {
      final samples = renderSoundEffect(SoundEffect.startup);
      expect(samples, isNotEmpty);
      expect(samples.length, greaterThan(kSoundSampleRate ~/ 2));
      var peak = 0.0;
      for (final sample in samples) {
        expect(sample.isFinite, isTrue);
        final abs = sample.abs();
        expect(abs, lessThanOrEqualTo(1.0));
        if (abs > peak) peak = abs;
      }
      expect(peak, greaterThan(0.1));
    });

    test('synthesizes every SoundEffect without NaN or clipping', () {
      for (final effect in SoundEffect.values) {
        final samples = renderSoundEffect(effect);
        expect(samples, isNotEmpty, reason: effect.name);
        for (final sample in samples) {
          expect(sample.isFinite, isTrue, reason: effect.name);
          expect(sample.abs(), lessThanOrEqualTo(1.0), reason: effect.name);
        }
      }
    });
  });
}
