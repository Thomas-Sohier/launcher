import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/audio/sound_effect.dart';
import 'package:switch_launcher/src/audio/sound_player.dart';

const _missing = 'launcher-test-no-such-device';

void main() {
  group('SoundEffects', () {
    test('is a silent no-op when the device cannot be opened', () async {
      final sfx = SoundEffects();
      await Future.wait([sfx.start(device: _missing), sfx.start()]);
      expect(sfx.isAvailable, isFalse);
      sfx
        ..play(SoundEffect.move)
        ..stopAll()
        ..volume = 2;
      expect(sfx.volume, 1);
      await sfx.dispose();
      await sfx.dispose();
    });

    test('ignores calls before start and after dispose', () async {
      final sfx = SoundEffects();
      sfx.play(SoundEffect.select);
      expect(sfx.volume, .7);
      expect(sfx.enabled, isTrue);
      await sfx.dispose();
      await sfx.start(device: _missing);
      sfx.play(SoundEffect.select);
      expect(sfx.isAvailable, isFalse);
    });
  });
}
