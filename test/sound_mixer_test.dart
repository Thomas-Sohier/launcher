import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/audio/application/sound_mixer.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';

Float32List _constant(int frames, double value) =>
    Float32List(frames)..fillRange(0, frames, value);

void main() {
  group('SoundMixer', () {
    test('renders silence when idle', () {
      final mixer = SoundMixer({SoundEffect.move: _constant(10, .5)});
      final out = Int16List(8)..fillRange(0, 8, 123);
      mixer.render(out);
      expect(out, everyElement(0));
      expect(mixer.active, isFalse);
    });

    test('plays a clip across blocks, then retires the voice', () {
      final mixer = SoundMixer({SoundEffect.select: _constant(12, .5)});
      mixer.trigger(SoundEffect.select);
      expect(mixer.active, isTrue);

      final out = Int16List(8);
      mixer.render(out);
      expect(out, everyElement((.5 * 32767).round()));
      expect(mixer.active, isTrue);

      mixer.render(out);
      expect(out.sublist(0, 4), everyElement((.5 * 32767).round()));
      expect(out.sublist(4), everyElement(0));
      expect(mixer.active, isFalse);
    });

    test('applies the volume and clamps it to [0, 1]', () {
      final mixer = SoundMixer({
        SoundEffect.move: _constant(4, .5),
      }, volume: .5);
      mixer.trigger(SoundEffect.move);
      final out = Int16List(4);
      mixer.render(out);
      expect(out, everyElement((.25 * 32767).round()));

      mixer.volume = 3;
      expect(mixer.volume, 1);
      mixer.volume = -1;
      expect(mixer.volume, 0);
      mixer.volume = double.nan;
      expect(mixer.volume, 0);
    });

    test('soft-clips stacked voices without overflowing', () {
      final mixer = SoundMixer({
        SoundEffect.move: _constant(4, .9),
        SoundEffect.select: _constant(4, .9),
        SoundEffect.back: _constant(4, -.9),
        SoundEffect.launch: _constant(4, -.9),
      });
      mixer
        ..trigger(SoundEffect.move)
        ..trigger(SoundEffect.select);
      final out = Int16List(4);
      mixer.render(out);
      expect(out, everyElement(allOf(greaterThan(30000), lessThan(32768))));

      mixer
        ..trigger(SoundEffect.back)
        ..trigger(SoundEffect.launch);
      mixer.render(out);
      expect(out, everyElement(allOf(lessThan(-30000), greaterThan(-32768))));
    });

    test('quiet signals pass through linearly', () {
      final mixer = SoundMixer({SoundEffect.move: _constant(2, -.3)});
      mixer.trigger(SoundEffect.move);
      final out = Int16List(2);
      mixer.render(out);
      expect(out, everyElement((-.3 * 32767).round()));
    });

    test(
      're-triggering the same effect early restarts instead of stacking',
      () {
        // 25 ms at 1 kHz = 25 frames.
        final mixer = SoundMixer({
          SoundEffect.move: _constant(100, .2),
        }, sampleRate: 1000);
        mixer.trigger(SoundEffect.move);
        mixer.render(Int16List(10));
        mixer.trigger(SoundEffect.move);
        expect(mixer.voiceCount, 1);

        final out = Int16List(100);
        mixer.render(out);
        // Restarted from frame 0: the whole clip still fits in this block.
        expect(out, everyElement((.2 * 32767).round()));
        expect(mixer.active, isFalse);
      },
    );

    test('re-triggering after the restart window stacks a new voice', () {
      final mixer = SoundMixer({
        SoundEffect.move: _constant(100, .2),
      }, sampleRate: 1000);
      mixer.trigger(SoundEffect.move);
      mixer.render(Int16List(30));
      mixer.trigger(SoundEffect.move);
      expect(mixer.voiceCount, 2);

      final out = Int16List(1);
      mixer.render(out);
      expect(out.single, (.4 * 32767).round());
    });

    test('caps concurrent voices by dropping the oldest', () {
      final mixer = SoundMixer({
        for (final effect in SoundEffect.values) effect: _constant(100, .01),
      }, maxVoices: 3);
      for (final effect in SoundEffect.values.take(5)) {
        mixer.trigger(effect);
      }
      expect(mixer.voiceCount, 3);

      final out = Int16List(1);
      mixer.render(out);
      expect(out.single, (.03 * 32767).round());

      mixer.stopAll();
      expect(mixer.active, isFalse);
    });

    test('missing or empty clips are ignored', () {
      final mixer = SoundMixer({SoundEffect.move: Float32List(0)});
      mixer
        ..trigger(SoundEffect.move)
        ..trigger(SoundEffect.back);
      expect(mixer.active, isFalse);
    });
  });
}
